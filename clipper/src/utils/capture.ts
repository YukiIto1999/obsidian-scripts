// Notes Clipper: configuration and pure helpers for the one-click capture.
//
// A click on the toolbar icon saves straight into a fixed vault, chosen only by
// whether text is selected on the page:
//   - selection present -> "word" note in the 言葉 vault, folder 収集
//   - no selection      -> "article" note in the 記事 vault, folder 保存
// The templates below are the built-in defaults for those two destinations.

import dayjs from 'dayjs';
import { Property, Template } from '../types/types';
import { safe_name } from './filters/safe_name';

export type CaptureKind = 'article' | 'word';

interface CaptureProfile {
	templateId: string;
	vault: string;
	folder: string;
}

export const CAPTURE_PROFILES: Record<CaptureKind, CaptureProfile> = {
	article: { templateId: 'notes-clipper-article', vault: '記事', folder: '保存' },
	word: { templateId: 'notes-clipper-word', vault: '言葉', folder: '収集' }
};

const OTHER_VAULTS = ['保管', '学習'];

// Longest page title / phrase kept in a file name, counted in code points.
// With the " YYYYMMDD-HHmmss" suffix this stays far below the Windows path limit.
const FILE_NAME_PART_MAX_CHARS = 80;

export function getDefaultVaults(): string[] {
	return [OTHER_VAULTS[0], CAPTURE_PROFILES.article.vault, CAPTURE_PROFILES.word.vault, OTHER_VAULTS[1]];
}

export function getCaptureKind(selectionText: string): CaptureKind {
	return selectionText.trim() ? 'word' : 'article';
}

function property(id: string, name: string, value: string): Property {
	return { id, name, value };
}

export function createArticleTemplate(): Template {
	const profile = CAPTURE_PROFILES.article;
	return {
		id: profile.templateId,
		name: '記事',
		behavior: 'create',
		noteNameFormat: '{{titleName}} {{noteStamp}}',
		path: profile.folder,
		noteContentFormat: '{{content}}',
		context: '',
		vault: profile.vault,
		triggers: [],
		properties: [
			property('article-type', 'type', 'article'),
			property('article-title', 'title', '{{title}}'),
			property('article-source', 'source', '{{url}}'),
			property('article-author', 'author', '{{author}}'),
			property('article-saved', 'saved', '{{date}}'),
			property('article-status', 'status', 'unread'),
			property('article-tags', 'tags', ''),
			property('article-description', 'description', '{{description}}'),
			property('article-image', 'image', '{{image}}')
		]
	};
}

export function createWordTemplate(): Template {
	const profile = CAPTURE_PROFILES.word;
	return {
		id: profile.templateId,
		name: '言葉',
		behavior: 'create',
		noteNameFormat: '{{phraseName}} {{noteStamp}}',
		path: profile.folder,
		noteContentFormat: '{{selectionQuote}}\n\n出典: {{title}}\n<{{url}}>',
		context: '',
		vault: profile.vault,
		triggers: [],
		properties: [
			property('word-type', 'type', 'word'),
			property('word-phrase', 'phrase', '{{phrase}}'),
			property('word-source-title', 'source_title', '{{title}}'),
			property('word-source', 'source', '{{url}}'),
			property('word-saved', 'saved', '{{date}}'),
			property('word-tags', 'tags', '')
		]
	};
}

export function createBuiltInTemplates(): Template[] {
	return [createArticleTemplate(), createWordTemplate()];
}

// Reduce arbitrary page text to one safe Windows file name component.
function toFileNamePart(text: string): string {
	const singleLine = text.replace(/\s+/g, ' ').trim();
	const limited = Array.from(singleLine).slice(0, FILE_NAME_PART_MAX_CHARS).join('');
	return safe_name(limited, 'windows').trim() || 'Untitled';
}

export interface CaptureSource {
	title: string;
	selectionText: string;
	selectionMarkdown: string;
}

// Template variables that only exist for the capture templates.
// - {{selectionText}}: plain text of the selection (newlines kept)
// - {{phrase}}: the selection on a single line, for YAML and note names
// - {{selectionQuote}}: the selection as a Markdown blockquote. Built here
//   rather than with the blockquote filter, which JSON-parses its input and
//   would strip quotes from a selection such as "word".
// - {{phraseName}} / {{titleName}}: Windows-safe, length-limited file name parts
// - {{noteStamp}}: second-resolution stamp that keeps note names distinct. The
//   'create' behavior never overwrites: Obsidian appends a number on a clash.
export function buildCaptureVariables(source: CaptureSource): Record<string, string> {
	const selectionText = source.selectionText.trim();
	const phrase = selectionText.replace(/\s+/g, ' ');
	const selectionQuote = source.selectionMarkdown
		? source.selectionMarkdown.split('\n').map(line => line ? `> ${line}` : '>').join('\n')
		: '';

	return {
		'{{selectionText}}': selectionText,
		'{{phrase}}': phrase,
		'{{selectionQuote}}': selectionQuote,
		'{{phraseName}}': selectionText ? toFileNamePart(phrase) : '',
		'{{titleName}}': toFileNamePart(source.title),
		'{{noteStamp}}': dayjs().format('YYYYMMDD-HHmmss')
	};
}
