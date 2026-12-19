#!/usr/bin/env node
// Loopback HTTP MCP bridge for using an external AI assistant with ALM4Dataverse setup.
// The bridge reads the launcher handshake itself, never exposes its setup token to
// the MCP client, and offers no action-execution tool. External plans appear in the
// setup browser for the operator to approve.

import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { randomUUID, timingSafeEqual } from 'node:crypto';
import {
    SYSTEM_MESSAGE,
    READ_REPOSITORY_FILE_SCHEMA,
    createReadRepositoryFileTool
} from './sidecar.mjs';

const DEFAULT_PROTOCOL = '2025-06-18';
const SERVER_VERSION = '1.0.0';
const MCP_INSTRUCTIONS = [
    ...SYSTEM_MESSAGE,
    '',
    'External MCP client rules:',
    '- Call get_setup_context or read alm4dataverse://context before answering.',
    '- Call list_actions or read alm4dataverse://actions before proposing changes.',
    '- Use context.setup for the whole new or modify setup overview, including step summaries and warnings, and context.promptChoice for the current screen choice. Treat the latest context as authoritative because setup refreshes it after manual operator work too. When promptChoice.supported is true and operatorOnly is false, propose one promptChoices item whose value matches its type and exact options. Never complete an operator-only confirmation or secret prompt.',
    '- Read context.operatorConfirmations for operator-only prompts that were shown and each recorded response. When the response is No, Back or Cancelled, do not automatically retry the same action; explain what was declined and ask how the user wants to proceed.',
    '- Use propose_plan only with actionId values returned by list_actions. The user must approve the plan in the setup page. Never claim the plan ran.',
    '- Use read_repository_file with a path from context.repository.files to read the complete contents of an existing repository text file. It is read-only and cannot read files outside the repository.',
    '- You have no tool to approve or execute a plan. If the user asks you to perform the action, propose a plan and tell them to approve it in setup.',
    '- Do not ask the user to paste tokens, handshake files, or setup URLs into the chat.'
].join('\n');

const TOOLS = [
    {
        name: 'get_setup_context',
        description: 'Read the sanitized description of the setup or dashboard screen currently open in ALM4Dataverse setup.',
        inputSchema: { type: 'object', properties: {}, additionalProperties: false }
    },
    {
        name: 'list_actions',
        description: 'List the registered actions currently available on the open screen. Payloads and host credentials are not exposed.',
        inputSchema: { type: 'object', properties: {}, additionalProperties: false }
    },
    {
        name: 'read_repository_file',
        description: 'Read the complete contents of an existing repository file using a path from context.repository.files. Read-only; never changes files.',
        inputSchema: READ_REPOSITORY_FILE_SCHEMA
    },
    {
        name: 'propose_plan',
        description: 'Ask setup to show a plan for the user to approve. This does not execute anything. Use only actionId values from list_actions. Repository file edits include complete new content and a reason. Screen choices answer the active prompt using the option labels or value type described by context.promptChoice.',
        inputSchema: {
            type: 'object',
            properties: {
                summary: { type: 'string', description: 'Short explanation of the plan.' },
                steps: {
                    type: 'array',
                    maxItems: 12,
                    items: {
                        type: 'object',
                        properties: {
                            actionId: { type: 'string' },
                            reason: { type: 'string' }
                        },
                        required: ['actionId', 'reason'],
                        additionalProperties: false
                    }
                },
                fileEdits: {
                    type: 'array',
                    maxItems: 12,
                    items: {
                        type: 'object',
                        properties: {
                            path: { type: 'string', description: 'Repository-relative path using forward slashes.' },
                            content: { type: 'string', description: 'Complete new file content.' },
                            reason: { type: 'string' }
                        },
                        required: ['path', 'content', 'reason'],
                        additionalProperties: false
                    }
                },
                promptChoices: {
                    type: 'array',
                    maxItems: 1,
                    items: {
                        type: 'object',
                        properties: {
                            reason: { type: 'string', description: 'Why this screen choice fits the setup.' },
                            value: {
                                anyOf: [
                                    { type: 'string', maxLength: 100000 },
                                    { type: 'boolean' },
                                    { type: 'array', maxItems: 80, items: { type: 'string' } }
                                ]
                            }
                        },
                        required: ['reason', 'value'],
                        additionalProperties: false
                    }
                }
            },
            required: ['summary'],
            additionalProperties: false
        }
    },
    {
        name: 'get_plan_status',
        description: 'Check whether a plan proposed in this session is waiting for approval, completed, failed, rejected, or no longer pending.',
        inputSchema: {
            type: 'object',
            properties: { planId: { type: 'string' } },
            required: ['planId'],
            additionalProperties: false
        }
    }
];

function parseArgs(argv) {
    let handshake = path.join(process.cwd(), '.alm4dataverse', 'setup-host.json');
    let port = 0;
    for (let i = 0; i < argv.length; i++) {
        if (argv[i] === '--handshake' && argv[i + 1]) {
            handshake = path.resolve(argv[++i]);
        } else if (argv[i] === '--port' && argv[i + 1] !== undefined) {
            const candidate = Number.parseInt(argv[++i], 10);
            if (Number.isInteger(candidate) && candidate >= 0 && candidate <= 65535) {
                port = candidate;
            }
        }
    }
    return { handshake, port };
}

function readHandshake(handshakePath) {
    let data;
    try {
        data = JSON.parse(fs.readFileSync(handshakePath, 'utf8'));
    } catch {
        throw new HostError(`ALM4Dataverse setup is not running (could not read ${handshakePath}).`);
    }
    const rawUrl = data.url || data.Url || '';
    if (!rawUrl) {
        throw new HostError('The ALM4Dataverse setup handshake has no active address. Setup may have finished.');
    }
    let parsed;
    try {
        parsed = new URL(rawUrl);
    } catch {
        throw new HostError('The ALM4Dataverse setup handshake address is invalid.');
    }
    if (parsed.hostname !== '127.0.0.1' && parsed.hostname !== 'localhost' && parsed.hostname !== '::1') {
        throw new HostError('The ALM4Dataverse setup handshake address is not loopback. The MCP bridge will not connect.');
    }
    const token = data.token || data.Token || parsed.searchParams.get('token') || '';
    if (!token) {
        throw new HostError('The ALM4Dataverse setup handshake has no active session. Setup may have finished.');
    }
    return { baseUrl: parsed.origin, token };
}

class HostError extends Error {}

async function request(handshakePath, pathname, init = {}) {
    const connection = readHandshake(handshakePath);
    const url = new URL(pathname, connection.baseUrl);
    url.searchParams.set('token', connection.token);
    let response;
    try {
        response = await fetch(url, {
            ...init,
            headers: {
                ...(init.headers || {}),
                'X-Setup-Token': connection.token
            },
            signal: AbortSignal.timeout(init.timeoutMs || 10000)
        });
    } catch {
        throw new HostError('Could not reach ALM4Dataverse setup. Keep the setup page open and running.');
    }
    if (!response.ok) {
        throw new HostError(`ALM4Dataverse setup rejected the request (HTTP ${response.status}).`);
    }
    return response;
}

async function getState(handshakePath) {
    const response = await request(handshakePath, 'api/state');
    const payload = await response.json();
    return { payload, state: payload.state || {} };
}

function requireAssistant(state) {
    const assistant = state.assistant;
    if (!assistant || assistant.enabled !== true) {
        throw new HostError('MCP access is not enabled in the open setup session. Choose "Use my own AI assistant" in the Copilot panel first.');
    }
    return assistant;
}

function textResult(text, structuredContent) {
    const result = { content: [{ type: 'text', text }] };
    if (structuredContent !== undefined) {
        result.structuredContent = structuredContent;
    }
    return result;
}

async function callTool(handshakePath, name, args) {
    if (name === 'get_setup_context') {
        const { state } = await getState(handshakePath);
        const assistant = requireAssistant(state);
        return textResult(JSON.stringify({
            surface: assistant.surface,
            context: assistant.context,
            instructionsResource: 'alm4dataverse://instructions'
        }, null, 2), { surface: assistant.surface, context: assistant.context });
    }
    if (name === 'list_actions') {
        const { state } = await getState(handshakePath);
        const assistant = requireAssistant(state);
        return textResult(JSON.stringify(assistant.actions || [], null, 2), { actions: assistant.actions || [] });
    }
    if (name === 'read_repository_file') {
        const readTool = createReadRepositoryFileTool({
            getRepositoryRoot: async () => {
                const bridgeToken = process.env.ALM4DATAVERSE_MCP_BRIDGE_TOKEN || '';
                if (!bridgeToken) {
                    throw new HostError('Repository files are not available on this screen.');
                }
                const { state } = await getState(handshakePath);
                requireAssistant(state);
                let response;
                try {
                    response = await request(handshakePath, 'api/copilot/repository-root', {
                        method: 'POST',
                        headers: { 'X-Copilot-Bridge-Token': bridgeToken }
                    });
                } catch {
                    throw new HostError('Repository files are not available on this screen.');
                }
                let payload;
                try { payload = await response.json(); } catch { payload = null; }
                if (!payload || typeof payload.root !== 'string') {
                    throw new HostError('Repository files are not available on this screen.');
                }
                return payload.root;
            }
        });
        let file;
        try {
            file = await readTool.handler(args || {});
        } catch (error) {
            throw new HostError(error instanceof Error ? error.message : 'The repository file could not be read.');
        }
        return textResult(JSON.stringify(file), file);
    }
    if (name === 'propose_plan') {
        if (!args || typeof args.summary !== 'string' || !args.summary.trim()) {
            throw new HostError('propose_plan needs a summary.');
        }
        if (args.steps !== undefined && !Array.isArray(args.steps)) {
            throw new HostError('propose_plan steps must be an array.');
        }
        if (args.fileEdits !== undefined && !Array.isArray(args.fileEdits)) {
            throw new HostError('propose_plan fileEdits must be an array.');
        }
        if (args.promptChoices !== undefined && !Array.isArray(args.promptChoices)) {
            throw new HostError('propose_plan promptChoices must be an array.');
        }
        const rawSteps = args.steps || [];
        const rawFileEdits = args.fileEdits || [];
        const rawPromptChoices = args.promptChoices || [];
        if (rawPromptChoices.length > 1) {
            throw new HostError('propose_plan allows at most one screen choice.');
        }
        if (rawSteps.length > 12 || rawFileEdits.length > 12 || rawSteps.length + rawFileEdits.length + rawPromptChoices.length < 1 || rawSteps.length + rawFileEdits.length + rawPromptChoices.length > 12) {
            throw new HostError('propose_plan needs between 1 and 12 steps, file edits or screen choices.');
        }
        const steps = rawSteps.map((step) => ({
            actionId: typeof step?.actionId === 'string' ? step.actionId : '',
            reason: typeof step?.reason === 'string' ? step.reason : ''
        }));
        if (steps.some((step) => !step.actionId || !step.reason)) {
            throw new HostError('Every plan step needs an actionId and a reason.');
        }
        const fileEdits = rawFileEdits.map((edit) => ({
            path: typeof edit?.path === 'string' ? edit.path : '',
            content: typeof edit?.content === 'string' ? edit.content : null,
            reason: typeof edit?.reason === 'string' ? edit.reason : ''
        }));
        if (fileEdits.some((edit) => !edit.path || edit.content === null || edit.content.length > 2000000 || !edit.reason)) {
            throw new HostError('Every file edit needs a path, complete content up to 2,000,000 characters, and a reason.');
        }
        const promptChoices = rawPromptChoices.map((choice) => {
            if (!choice || typeof choice !== 'object' || typeof choice.reason !== 'string' || !choice.reason.trim() || !('value' in choice)) {
                throw new HostError('Every screen choice needs a reason and a value.');
            }
            const value = choice.value;
            const valueIsString = typeof value === 'string' && value.length <= 100000;
            const valueIsBoolean = typeof value === 'boolean';
            const valueIsLabels = Array.isArray(value) && value.length <= 80 && value.every((item) => typeof item === 'string');
            if (!valueIsString && !valueIsBoolean && !valueIsLabels) {
                throw new HostError('A screen choice value must be a string, boolean or array of option labels.');
            }
            return { reason: choice.reason.trim(), value: Array.isArray(value) ? [...value] : value };
        });
        const { state } = await getState(handshakePath);
        requireAssistant(state);
        if (state.copilot?.plan) {
            throw new HostError('Setup already has a plan waiting for user approval. Resolve that plan before proposing another.');
        }
        const requestId = randomUUID();
        await request(handshakePath, 'api/action', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                action: 'copilot',
                operation: 'propose-external',
                requestId,
                summary: args.summary,
                steps,
                fileEdits,
                promptChoices
            })
        });
        const deadline = Date.now() + 10000;
        let result = null;
        while (Date.now() < deadline) {
            const current = await getState(handshakePath);
            const mcpResult = current.state.copilot?.mcpResult;
            if (mcpResult && mcpResult.requestId === requestId) {
                result = mcpResult;
                break;
            }
            await new Promise((resolve) => setTimeout(resolve, 100));
        }
        if (!result) {
            throw new HostError('Setup did not acknowledge the plan. It may still be busy; check the setup page.');
        }
        if (result.status === 'error') {
            throw new HostError(String(result.message || 'Setup rejected the proposed plan.'));
        }
        return textResult(
            `Plan ${result.planId} is waiting for the user to approve it in the ALM4Dataverse setup page. Nothing has run. Ask the user to review and approve or dismiss it in setup, then use get_plan_status.`,
            { planId: result.planId, status: 'pending-approval' }
        );
    }
    if (name === 'get_plan_status') {
        const planId = String(args?.planId || '');
        if (!planId) {
            throw new HostError('get_plan_status needs a planId.');
        }
        const { state } = await getState(handshakePath);
        requireAssistant(state);
        if (state.copilot?.plan && state.copilot.plan.id === planId) {
            return textResult(JSON.stringify({ planId, status: 'pending-approval' }), { planId, status: 'pending-approval' });
        }
        const lastPlan = state.copilot?.lastPlan;
        if (lastPlan && lastPlan.id === planId) {
            return textResult(JSON.stringify(lastPlan), lastPlan);
        }
        const unknown = { planId, status: 'no-longer-pending', message: 'The plan is not current and has no recorded outcome in this setup session.' };
        return textResult(JSON.stringify(unknown), unknown);
    }
    throw new HostError(`Unknown tool '${name}'.`);
}

function instructionsResource(handshakePath) {
    return {
        uri: 'alm4dataverse://instructions',
        name: 'ALM4Dataverse setup assistant instructions',
        description: 'Instructions for using setup context and proposing plans safely.',
        mimeType: 'text/plain'
    };
}

async function readResource(handshakePath, uri) {
    if (uri === 'alm4dataverse://instructions') {
        return { uri, mimeType: 'text/plain', text: MCP_INSTRUCTIONS };
    }
    if (uri === 'alm4dataverse://context') {
        const { state } = await getState(handshakePath);
        const assistant = requireAssistant(state);
        return { uri, mimeType: 'application/json', text: JSON.stringify({ surface: assistant.surface, context: assistant.context }, null, 2) };
    }
    if (uri === 'alm4dataverse://actions') {
        const { state } = await getState(handshakePath);
        const assistant = requireAssistant(state);
        return { uri, mimeType: 'application/json', text: JSON.stringify(assistant.actions || [], null, 2) };
    }
    throw new HostError(`Unknown resource '${uri}'.`);
}

export function createMcpHandler({ handshakePath, write = (line) => process.stdout.write(line) }) {
    let initialized = false;
    const send = (message) => write(`${JSON.stringify(message)}\n`);

    async function handle(message) {
        if (!message || typeof message !== 'object' || message.jsonrpc !== '2.0') {
            return;
        }
        const isNotification = !Object.prototype.hasOwnProperty.call(message, 'id');
        const { id, method, params = {} } = message;
        if (isNotification) {
            return;
        }
        const reply = (result) => send({ jsonrpc: '2.0', id, result });
        const fail = (code, text) => send({ jsonrpc: '2.0', id, error: { code, message: text } });
        try {
            if (method === 'initialize') {
                initialized = true;
                reply({
                    protocolVersion: typeof params.protocolVersion === 'string' ? params.protocolVersion : DEFAULT_PROTOCOL,
                    capabilities: { tools: {}, resources: {}, prompts: {} },
                    serverInfo: { name: 'alm4dataverse-setup', version: SERVER_VERSION },
                    instructions: MCP_INSTRUCTIONS
                });
                return;
            }
            if (!initialized) {
                fail(-32002, 'Server has not been initialized.');
                return;
            }
            if (method === 'ping') {
                reply({});
                return;
            }
            if (method === 'tools/list') {
                reply({ tools: TOOLS });
                return;
            }
            if (method === 'tools/call') {
                const name = String(params.name || '');
                try {
                    const result = await callTool(handshakePath, name, params.arguments || {});
                    reply(result);
                } catch (error) {
                    const result = { content: [{ type: 'text', text: error instanceof HostError ? error.message : 'The setup bridge failed.' }], isError: true };
                    reply(result);
                }
                return;
            }
            if (method === 'resources/list') {
                reply({
                    resources: [
                        instructionsResource(handshakePath),
                        { uri: 'alm4dataverse://context', name: 'Current setup context', description: 'Sanitized screen context for the open setup page.', mimeType: 'application/json' },
                        { uri: 'alm4dataverse://actions', name: 'Available registered actions', description: 'Actions that may be proposed for user approval.', mimeType: 'application/json' }
                    ]
                });
                return;
            }
            if (method === 'resources/read') {
                const contents = [await readResource(handshakePath, String(params.uri || ''))];
                reply({ contents });
                return;
            }
            if (method === 'prompts/list') {
                reply({
                    prompts: [{
                        name: 'setup_assistant',
                        description: 'Instruction and current context for helping with the open ALM4Dataverse setup screen.',
                        arguments: []
                    }]
                });
                return;
            }
            if (method === 'prompts/get') {
                const context = await readResource(handshakePath, 'alm4dataverse://context');
                reply({
                    description: 'ALM4Dataverse setup assistant prompt',
                    messages: [
                        { role: 'user', content: { type: 'text', text: MCP_INSTRUCTIONS } },
                        { role: 'user', content: { type: 'text', text: context.text } }
                    ]
                });
                return;
            }
            fail(-32601, `Method not found: ${method}`);
        } catch (error) {
            if (method === 'tools/call') {
                const text = error instanceof HostError ? error.message : 'The setup bridge failed.';
                send({ jsonrpc: '2.0', id, result: { content: [{ type: 'text', text }], isError: true } });
                return;
            }
            fail(-32000, error instanceof HostError ? error.message : 'ALM4Dataverse setup is unavailable.');
        }
    }

    return { handle };
}

const HTTP_BODY_LIMIT = 1024 * 1024;
const HTTP_LOOPBACK_ADDRESSES = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);

function sendJson(res, status, payload, headers = {}) {
    res.writeHead(status, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
        ...headers
    });
    res.end(JSON.stringify(payload));
}

function hasBearerToken(authorization, token) {
    const supplied = Buffer.from(String(authorization || ''), 'utf8');
    const expected = Buffer.from(`Bearer ${token}`, 'utf8');
    return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

export async function startHttpBridge({ handshakePath, token, port = 0, host = '127.0.0.1', write = (line) => process.stdout.write(line) } = {}) {
    if (typeof token !== 'string' || !token.trim()) {
        throw new Error('An HTTP MCP token is required.');
    }
    if (host !== '127.0.0.1') {
        throw new Error('The HTTP MCP server only binds to loopback.');
    }

    let pendingReply = '';
    const handler = createMcpHandler({
        handshakePath,
        write: (line) => { pendingReply += line; }
    });
    let requestQueue = Promise.resolve();
    function processMessage(message) {
        const task = requestQueue.then(async () => {
            pendingReply = '';
            await handler.handle(message);
            const reply = pendingReply;
            pendingReply = '';
            return reply;
        });
        requestQueue = task.catch(() => {});
        return task;
    }

    const server = http.createServer((req, res) => {
        if (!HTTP_LOOPBACK_ADDRESSES.has(String(req.socket.remoteAddress || ''))) {
            sendJson(res, 403, { jsonrpc: '2.0', id: null, error: { code: -32000, message: 'HTTP MCP only accepts loopback connections.' } });
            return;
        }
        if (req.headers.origin) {
            sendJson(res, 403, { jsonrpc: '2.0', id: null, error: { code: -32000, message: 'Browser-origin requests are not accepted.' } });
            return;
        }
        const url = new URL(req.url || '/', `http://${host}`);
        if (url.pathname !== '/mcp' && url.pathname !== '/mcp/') {
            sendJson(res, 404, { jsonrpc: '2.0', id: null, error: { code: -32000, message: 'Not found.' } });
            return;
        }
        if (req.method !== 'POST') {
            sendJson(res, 405, { jsonrpc: '2.0', id: null, error: { code: -32000, message: 'Use POST for MCP HTTP requests.' } }, { Allow: 'POST' });
            return;
        }
        if (!hasBearerToken(req.headers.authorization, token)) {
            sendJson(res, 401, { jsonrpc: '2.0', id: null, error: { code: -32001, message: 'Unauthorized.' } }, { 'WWW-Authenticate': 'Bearer' });
            return;
        }

        let body = '';
        let tooLarge = false;
        req.setEncoding('utf8');
        req.on('data', (chunk) => {
            if (tooLarge) {
                return;
            }
            body += chunk;
            if (body.length > HTTP_BODY_LIMIT) {
                tooLarge = true;
            }
        });
        req.on('end', async () => {
            if (tooLarge) {
                sendJson(res, 413, { jsonrpc: '2.0', id: null, error: { code: -32600, message: 'Request body is too large.' } });
                return;
            }
            let message;
            try {
                message = JSON.parse(body);
            } catch {
                sendJson(res, 400, { jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } });
                return;
            }
            if (!message || typeof message !== 'object' || Array.isArray(message) || message.jsonrpc !== '2.0') {
                sendJson(res, 400, { jsonrpc: '2.0', id: null, error: { code: -32600, message: 'Invalid Request' } });
                return;
            }
            const notification = !Object.prototype.hasOwnProperty.call(message, 'id');
            try {
                const reply = await processMessage(message);
                if (notification || !reply.trim()) {
                    res.writeHead(202, { 'Cache-Control': 'no-store' });
                    res.end();
                    return;
                }
                res.writeHead(200, {
                    'Content-Type': 'application/json; charset=utf-8',
                    'Cache-Control': 'no-store'
                });
                res.end(reply.trim());
            } catch {
                sendJson(res, 500, { jsonrpc: '2.0', id: message.id ?? null, error: { code: -32603, message: 'Internal error' } });
            }
        });
    });

    await new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(port, host, () => {
            server.off('error', reject);
            resolve();
        });
    });
    const address = server.address();
    const actualPort = address && typeof address === 'object' ? address.port : port;
    const endpointUrl = `http://${host}:${actualPort}/mcp`;
    write(`MCP_HTTP_READY ${actualPort}\n`);
    return {
        server,
        port: actualPort,
        url: endpointUrl,
        close: () => new Promise((resolve) => {
            server.close(() => resolve());
            if (typeof server.closeAllConnections === 'function') {
                server.closeAllConnections();
            }
        })
    };
}

export async function runHttpBridge({ handshakePath, token, port = 0, output = process.stdout } = {}) {
    const running = await startHttpBridge({
        handshakePath,
        token,
        port,
        write: (line) => output.write(line)
    });
    await new Promise((resolve) => {
        const stop = async () => {
            try { await running.close(); } finally { resolve(); }
        };
        process.once('SIGINT', stop);
        process.once('SIGTERM', stop);
    });
}

function isDirectExecution() {
    const entry = process.argv[1];
    if (!entry) {
        return false;
    }
    try {
        return fs.realpathSync(fileURLToPathSafe(import.meta.url)) === fs.realpathSync(path.resolve(entry));
    } catch {
        return false;
    }
}

function fileURLToPathSafe(url) {
    return decodeURIComponent(new URL(url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
}

if (isDirectExecution()) {
    const { handshake, port } = parseArgs(process.argv.slice(2));
    const token = process.env.ALM4DATAVERSE_MCP_HTTP_TOKEN || '';
    if (!token) {
        process.stderr.write('ALM4DATAVERSE_MCP_HTTP_TOKEN is required.\n');
        process.exit(1);
    }
    await runHttpBridge({ handshakePath: handshake, token, port });
}
export { MCP_INSTRUCTIONS, readHandshake, HostError };
