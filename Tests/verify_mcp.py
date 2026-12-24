#!/usr/bin/env python3
"""Verify MCP tool discovery; optionally exercise an isolated local review session."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('--app', type=Path, default=Path(__file__).resolve().parents[1] / 'build/Second Draft.app')
parser.add_argument('--session', action='store_true', help='Launch the given app and exercise a review using an ephemeral sample document')
args = parser.parse_args()
app = args.app.resolve()
server = app / 'Contents/MacOS/SecondDraftMCP'
process = subprocess.Popen([str(server)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                           env={**os.environ, 'SECOND_DRAFT_APP': str(app)})
next_id = 0


def request(method, params=None):
    global next_id
    next_id += 1
    process.stdin.write(json.dumps({'jsonrpc': '2.0', 'id': next_id, 'method': method, 'params': params or {}}) + '\n')
    process.stdin.flush()
    response = json.loads(process.stdout.readline())
    assert response.get('id') == next_id and 'result' in response, response
    return response['result']


def call(name, arguments, expected_error=False):
    result = request('tools/call', {'name': name, 'arguments': arguments})
    assert result.get('isError', False) == expected_error, result
    response = json.loads(result['content'][0]['text'])
    assert not any(key in response for key in ['script', 'text', 'quote', 'transcript', 'notes'])
    return response


try:
    response = request('initialize', {'protocolVersion': '2025-11-25', 'capabilities': {}, 'clientInfo': {'name': 'test', 'version': '1'}})
    assert response['protocolVersion'] == '2025-11-25'
    assert 'tools' in response['capabilities']
    discovered = request('server/discover', {'_meta': {'io.modelcontextprotocol/protocolVersion': '2026-07-28'}})
    assert '2026-07-28' in discovered['supportedVersions']
    assert discovered['resultType'] == 'complete' and discovered['ttlMs'] == 0 and discovered['cacheScope'] == 'private'
    listed = request('tools/list', {'_meta': {'io.modelcontextprotocol/protocolVersion': '2026-07-28'}})
    assert listed['resultType'] == 'complete' and listed['cacheScope'] == 'private'
    assert {tool['name'] for tool in listed['tools']} == {'start_review', 'review_control', 'read_passage', 'add_comment', 'end_review'}
    print('MCP protocol and tool discovery checks passed.')
    if args.session:
        with tempfile.TemporaryDirectory(prefix='second-draft-review-test-') as folder:
            script = Path(folder) / 'sample.md'
            script.write_text('# Test script\n\n> First sentence. Second sentence.\n\n[GRAPHIC: skip this]\n\n> A final passage.\n')
            session = call('start_review', {'path': str(script), 'provider': 'assistant', 'autoplay': False})['session']
            try:
                assert call('review_control', {'session': session, 'action': 'status'})['passages'] == 2
                assert call('read_passage', {'session': session, 'action': 'current'})['spokenText'] == 'First sentence. Second sentence.'
                assert call('read_passage', {'session': session, 'action': 'next'})['spokenText'] == 'A final passage.'
                assert call('read_passage', {'session': session, 'action': 'next'})['finished'] is True
                assert call('review_control', {'session': session, 'action': 'seek', 'position': 2})['position'] == 2
                assert call('add_comment', {'session': session, 'text': 'Sample review feedback.'})['savedComments'] == 1
            finally:
                assert call('end_review', {'session': session})['savedComments'] == 1
            call('review_control', {'session': session, 'action': 'status'}, expected_error=True)
            print('MCP temporary review lifecycle checks passed.')
finally:
    process.stdin.close()
    process.wait(timeout=5)
