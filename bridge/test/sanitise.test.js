import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { JSDOM } from 'jsdom';

import { claude, chatgpt } from '../src/adapters.js';
import { sanitise } from '../sanitise.mjs';

const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const extract = (adapter, html, url) =>
	adapter.extract(new JSDOM(html, { url }).window.document, new URL(url));

for (const [adapter, fixture, url] of [
	[claude, 'claude-conversation.html', 'https://claude.ai/chat/a'],
	[chatgpt, 'chatgpt-conversation.html', 'https://chatgpt.com/c/a'],
]) {
	test(`a sanitised ${adapter.id} page keeps its turns`, () => {
		const before = extract(adapter, read(`fixtures/${fixture}`), url);
		const after = extract(adapter, sanitise(read(`fixtures/${fixture}`)), url);
		assert.equal(after.ok, true, after.reason);
		assert.deepEqual(
			after.conversation.turns.map((t) => t.role),
			before.conversation.turns.map((t) => t.role)
		);
	});
}

test('nothing readable survives', () => {
	const out = sanitise(
		'<title>Secret plan</title><!-- Zanzibar --><div title="Zanzibar" data-testid="user-message-9f8e7d6c5b">'
			+ '<a href="https://zanzibar.example/9">Zanzibar 42</a></div><script>var k="Zanzibar"</script>'
	);
	assert.doesNotMatch(out, /zanzibar|secret|9f8e7d6c|42/i);
	assert.match(out, /data-testid="user-message-0"/);
});

test('the three version numbers agree', () => {
	const project = read('../../Clipboard_saver.xcodeproj/project.pbxproj');
	const app = [...new Set([...project.matchAll(/MARKETING_VERSION = ([^;]+);/g)].map((m) => m[1]))];
	const extension = JSON.parse(read('../extension/manifest.json')).version;
	assert.deepEqual(app, [extension]);
	assert.equal(JSON.parse(read('../package.json')).version, extension);
});
