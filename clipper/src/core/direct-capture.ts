// Notes Clipper: one-click capture for the toolbar popup.
// The destination comes only from the selection, and the note is handed to
// Obsidian after extraction and template compilation have finished.

import browser from '../utils/browser-polyfill';
import { Property } from '../types/types';
import { loadSettings, generalSettings, incrementStat } from '../utils/storage-utils';
import { loadTemplates } from '../managers/template-manager';
import { extractPageContent, initializePageContent } from '../utils/content-extractor';
import { compileTemplate } from '../utils/template-compiler';
import { generateFrontmatter, saveToObsidian } from '../utils/obsidian-note-creator';
import { formatPropertyValue } from '../utils/shared';
import { unescapeValue } from '../utils/string-utils';
import { isBlankPage, isValidUrl, isRestrictedUrl } from '../utils/active-tab-manager';
import { addBrowserClassToHtml } from '../utils/browser-detection';
import { getMessage, setupLanguageAndDirection, translatePage } from '../utils/i18n';
import { CAPTURE_PROFILES, CaptureKind, buildCaptureVariables, getCaptureKind } from '../utils/capture';

type CaptureState = 'working' | 'sent' | 'failed';

interface CaptureResult {
	kind: CaptureKind;
	vault: string;
	folder: string;
	noteName: string;
}

const SENT_LINGER_MS = 1000;

class CaptureError extends Error {
	constructor(readonly messageKey: string) {
		super(messageKey);
	}
}

function getElement(id: string): HTMLElement {
	const element = document.getElementById(id);
	if (!element) {
		throw new Error(`Missing element #${id}`);
	}
	return element;
}

function renderState(state: CaptureState, title: string, detail: string): void {
	getElement('capture').dataset.state = state;
	getElement('capture-title').textContent = title;
	getElement('capture-detail').textContent = detail;
	getElement('capture-retry').hidden = state !== 'failed';
}

function describeError(error: unknown): string {
	if (error instanceof CaptureError) {
		return getMessage(error.messageKey);
	}
	return error instanceof Error ? error.message : String(error);
}

async function getActiveTabId(): Promise<number> {
	const response = await browser.runtime.sendMessage({ action: "getActiveTab" }) as { tabId?: number; error?: string } | undefined;
	if (!response || response.error || !response.tabId) {
		throw new CaptureError('pleaseReload');
	}
	return response.tabId;
}

async function getTabUrl(tabId: number): Promise<string> {
	const response = await browser.runtime.sendMessage({ action: "getTabInfo", tabId }) as { success?: boolean; tab?: { id: number; url: string }; error?: string } | undefined;
	if (!response || !response.success || !response.tab) {
		throw new Error((response && response.error) || 'Failed to get tab info');
	}
	return response.tab.url;
}

async function captureTab(tabId: number): Promise<CaptureResult> {
	const url = await getTabUrl(tabId);
	if (!url || isBlankPage(url)) {
		throw new CaptureError('pageCannotBeClipped');
	}
	if (!isValidUrl(url)) {
		throw new CaptureError('onlyHttpSupported');
	}
	if (isRestrictedUrl(url)) {
		throw new CaptureError('pageCannotBeClipped');
	}

	const [extracted, templates] = await Promise.all([extractPageContent(tabId), loadTemplates()]);
	if (!extracted) {
		throw new Error('Unable to extract page content.');
	}

	if (typeof extracted.selectionText !== 'string') {
		throw new CaptureError('pleaseReload');
	}
	if (extracted.selectionUnreadable) {
		throw new CaptureError('captureSelectionInFrame');
	}
	const selectionText = extracted.selectionText;
	const kind = getCaptureKind(selectionText);
	const profile = CAPTURE_PROFILES[kind];
	const template = templates.find(candidate => candidate.id === profile.templateId);
	if (!template) {
		throw new Error(`Template ${profile.templateId} not found`);
	}

	const page = await initializePageContent(
		extracted.content,
		kind === 'word' ? extracted.selectedHtml : '',
		extracted.extractedContent,
		url,
		extracted.schemaOrgData,
		extracted.fullHtml,
		extracted.highlights || [],
		extracted.title,
		extracted.author,
		extracted.description,
		extracted.favicon,
		extracted.image,
		extracted.published,
		extracted.site,
		extracted.wordCount,
		extracted.language || '',
		extracted.metaTags
	);
	const variables = {
		...page.currentVariables,
		...buildCaptureVariables({
			title: extracted.title,
			selectionText,
			selectionMarkdown: page.currentVariables['{{selection}}'] ?? ''
		})
	};
	const compile = (text: string) => compileTemplate(tabId, text, variables, url);

	const properties: Property[] = await Promise.all(template.properties.map(async (property) => {
		const type = generalSettings.propertyTypes.find(propertyType => propertyType.name === property.name)?.type || 'text';
		const compiled = await compile(unescapeValue(property.value));
		return { id: property.id, name: property.name, value: formatPropertyValue(compiled, type, property.value) };
	}));
	const [noteName, folder, body] = await Promise.all([
		compile(template.noteNameFormat),
		compile(template.path),
		template.noteContentFormat ? compile(template.noteContentFormat) : Promise.resolve('')
	]);

	const vault = template.vault || profile.vault;
	const fileContent = await generateFrontmatter(properties) + body;
	await saveToObsidian(fileContent, noteName.trim(), folder.trim(), vault, template.behavior);

	// Statistics are recorded after the handoff, so a failure here is not a failed clip.
	try {
		await incrementStat('addToObsidian', vault, folder, url, extracted.title);
	} catch (error) {
		console.warn('Failed to record clip statistics:', error);
	}

	return { kind, vault, folder: folder.trim(), noteName: noteName.trim() };
}

async function openSettings(): Promise<void> {
	try {
		await browser.runtime.sendMessage({ action: "openOptionsPage" });
		window.close();
	} catch (error) {
		console.error('Error opening options page:', error);
	}
}

export async function initializeCapturePopup(): Promise<void> {
	await translatePage();
	await setupLanguageAndDirection();
	await addBrowserClassToHtml();

	getElement('capture-retry').addEventListener('click', () => window.location.reload());
	getElement('capture-settings').addEventListener('click', openSettings);

	try {
		await loadSettings();
		const result = await captureTab(await getActiveTabId());
		const titleKey = result.kind === 'word' ? 'captureSentWord' : 'captureSentArticle';
		renderState('sent', getMessage(titleKey), `${result.vault} / ${result.folder} / ${result.noteName}`);
		setTimeout(() => window.close(), SENT_LINGER_MS);
	} catch (error) {
		console.error('Notes Clipper capture failed:', error);
		renderState('failed', getMessage('captureFailed'), describeError(error));
	}
}
