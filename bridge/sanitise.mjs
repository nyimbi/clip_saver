#!/usr/bin/env node
// Turns a saved chat page into a fixture that is safe to commit: the structure
// the adapters read is kept, and every word, link and identifier is replaced.
//
//   node sanitise.mjs saved-page.html > test/fixtures/real-claude.html
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { JSDOM } from 'jsdom';

const KEEP = new Set(['class', 'role', 'data-testid', 'data-message-author-role']);
const ROLES = new Set(['user', 'assistant', 'system', 'tool']);

const mask = (text) => text.replace(/\p{Lu}/gu, 'X').replace(/\p{L}/gu, 'x').replace(/\p{N}/gu, '0');

export function sanitise(html) {
	const dom = new JSDOM(html);
	const { document, NodeFilter } = dom.window;
	for (const node of document.querySelectorAll('script, style, noscript, iframe, template, link, meta, svg > *')) {
		node.remove();
	}

	const walker = document.createTreeWalker(document, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_COMMENT);
	const nodes = [];
	while (walker.nextNode()) nodes.push(walker.currentNode);
	for (const node of nodes) {
		if (node.nodeType === 8) node.remove();
		else node.textContent = mask(node.textContent);
	}

	let messages = 0;
	for (const element of document.querySelectorAll('*')) {
		for (const { name, value } of Array.from(element.attributes)) {
			if (name === 'data-message-id') element.setAttribute(name, `m${++messages}`);
			else if (!KEEP.has(name)) element.removeAttribute(name);
			else if (name === 'data-message-author-role' && !ROLES.has(value)) element.setAttribute(name, mask(value));
			// Long runs of hex are identifiers, not part of any selector.
			else element.setAttribute(name, value.replace(/[0-9a-f]{8}[0-9a-f-]*/gi, '0'));
		}
	}
	return dom.serialize();
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
	const file = process.argv[2];
	if (!file) {
		console.error('usage: node sanitise.mjs <saved-page.html>');
		process.exit(2);
	}
	process.stdout.write(sanitise(readFileSync(file, 'utf8')));
}
