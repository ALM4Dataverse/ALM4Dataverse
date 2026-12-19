import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { createMcpHandler, readHandshake, MCP_INSTRUCTIONS, startHttpBridge } from '../mcp-bridge.mjs';
import { SYSTEM_MESSAGE } from '../sidecar.mjs';

async function startHost(stateRef) {
    const posted = [];
    const server = http.createServer((req, res) => {
        const url = new URL(req.url, 'http://127.0.0.1');
        if (req.headers['x-setup-token'] !== 'test-token') {
            res.writeHead(403); res.end(); return;
        }
        if (url.pathname === '/api/state') {
            res.setHeader('Content-Type', 'application/json');
            res.end(JSON.stringify({ version: 1, state: stateRef.state }));
            return;
        }
        if (url.pathname === '/api/copilot/repository-root' && req.method === 'POST') {
            if (req.headers['x-copilot-bridge-token'] !== 'bridge-token') {
                res.writeHead(403);
                res.end();
                return;
            }
            res.setHeader('Content-Type', 'application/json');
            res.end(JSON.stringify({ root: stateRef.repositoryRoot || '' }));
            return;
        }
        if (url.pathname === '/api/action' && req.method === 'POST') {
            let body = '';
            req.on('data', (chunk) => { body += chunk; });
            req.on('end', () => {
                const action = JSON.parse(body);
                posted.push(action);
                const allowed = new Set((stateRef.state.assistant?.actions || []).map((a) => a.id));
                if (action.operation !== 'propose-external') {
                    res.writeHead(400); res.end(); return;
                }
                if (!action.steps.every((step) => allowed.has(step.actionId))) {
                    stateRef.state.copilot.mcpResult = { requestId: action.requestId, status: 'error', message: 'Unknown action.' };
                } else {
                    stateRef.state.copilot.plan = {
                        id: 'plan-123',
                        summary: action.summary,
                        steps: action.steps.map((step) => ({ actionId: step.actionId, title: 'Start EXPORT on develop' })),
                        fileEdits: action.fileEdits.map((edit) => ({ path: edit.path, change: 'create' }))
                    };
                    stateRef.state.copilot.mcpResult = { requestId: action.requestId, status: 'pending', planId: 'plan-123' };
                }
                res.setHeader('Content-Type', 'application/json');
                res.end('{"ok":true}');
            });
            return;
        }
        res.writeHead(404); res.end();
    });
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    return { server, posted, port: server.address().port };
}

function setupTempHandshake(port, token = 'test-token') {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mcp-bridge-'));
    const file = path.join(dir, 'setup-host.json');
    fs.writeFileSync(file, JSON.stringify({ url: `http://127.0.0.1:${port}/?token=${token}`, token }));
    return { dir, file };
}

function instrumentedHandler(handshakeFile) {
    const output = [];
    const handler = createMcpHandler({ handshakePath: handshakeFile, write: (line) => output.push(line) });
    async function invoke(message) {
        output.length = 0;
        await handler.handle(message);
        return output.length ? JSON.parse(output.join('').trim()) : null;
    }
    return invoke;
}

test('MCP bridge shares the setup instructions and exposes no direct execution tool', async () => {
    const stateRef = {
        state: {
            assistant: { enabled: true, surface: 'Project dashboard', context: { branch: 'develop' }, actions: [{ id: 'export-1', title: 'Start EXPORT', summary: 'Starts export.', risk: 'normal', requiresConfirmation: false }] },
            copilot: { plan: null, lastPlan: null, mcpResult: null }
        }
    };
    const host = await startHost(stateRef);
    const handshake = setupTempHandshake(host.port);
    try {
        const invoke = instrumentedHandler(handshake.file);
        const init = await invoke({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18' } });
        assert.equal(init.result.serverInfo.name, 'alm4dataverse-setup');
        assert.match(init.result.instructions, /user must approve/i);
        assert.ok(init.result.instructions.includes(SYSTEM_MESSAGE[0]));
        assert.ok(MCP_INSTRUCTIONS.includes('alm4dataverse://context'));
        assert.match(MCP_INSTRUCTIONS, /context\.operatorConfirmations/);
        assert.match(MCP_INSTRUCTIONS, /do not automatically retry/i);

        const tools = await invoke({ jsonrpc: '2.0', id: 2, method: 'tools/list' });
        const names = tools.result.tools.map((tool) => tool.name);
        assert.deepEqual(names, ['get_setup_context', 'list_actions', 'read_repository_file', 'propose_plan', 'get_plan_status']);
        assert.equal(names.some((name) => /execute|approve/i.test(name)), false);

        const context = await invoke({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'get_setup_context', arguments: {} } });
        assert.match(context.result.content[0].text, /Project dashboard/);
        assert.equal(context.result.structuredContent.context.branch, 'develop');
        assert.equal(JSON.stringify(context).includes('test-token'), false);

        const actions = await invoke({ jsonrpc: '2.0', id: 4, method: 'tools/call', params: { name: 'list_actions', arguments: {} } });
        assert.equal(actions.result.structuredContent.actions[0].id, 'export-1');
        assert.equal(JSON.stringify(actions).includes('payload'), false);
    } finally {
        handshake.cleanup?.();
        await new Promise((resolve) => host.server.close(resolve));
        fs.rmSync(handshake.dir, { recursive: true, force: true });
    }
});

test('propose_plan posts only a proposal and waits for its status in setup', async () => {
    const stateRef = {
        state: {
            assistant: { enabled: true, surface: 'Project dashboard', context: {}, actions: [{ id: 'export-1', title: 'Start EXPORT', summary: 'Starts export.', risk: 'normal', requiresConfirmation: false }] },
            copilot: { plan: null, lastPlan: null, mcpResult: null }
        }
    };
    const host = await startHost(stateRef);
    const handshake = setupTempHandshake(host.port);
    try {
        const invoke = instrumentedHandler(handshake.file);
        await invoke({ jsonrpc: '2.0', id: 1, method: 'initialize', params: {} });
        const proposed = await invoke({
            jsonrpc: '2.0', id: 5, method: 'tools/call',
            params: { name: 'propose_plan', arguments: { summary: 'Export develop', steps: [{ actionId: 'export-1', reason: 'User asked to export.' }] } }
        });
        assert.match(proposed.result.content[0].text, /waiting for the user/i);
        assert.deepEqual(proposed.result.structuredContent, { planId: 'plan-123', status: 'pending-approval' });
        assert.equal(host.posted.length, 1);
        assert.equal(host.posted[0].action, 'copilot');
        assert.equal(host.posted[0].operation, 'propose-external');
        assert.equal(JSON.stringify(host.posted[0]).includes('execute'), false);
        assert.deepEqual(host.posted[0].steps, [{ actionId: 'export-1', reason: 'User asked to export.' }]);
        assert.deepEqual(host.posted[0].fileEdits, []);
        assert.deepEqual(host.posted[0].promptChoices, []);

        const pending = await invoke({ jsonrpc: '2.0', id: 6, method: 'tools/call', params: { name: 'get_plan_status', arguments: { planId: 'plan-123' } } });
        assert.equal(pending.result.structuredContent.status, 'pending-approval');
        stateRef.state.copilot.plan = null;
        stateRef.state.copilot.lastPlan = { id: 'plan-123', status: 'completed', message: 'Started export.' };
        const done = await invoke({ jsonrpc: '2.0', id: 7, method: 'tools/call', params: { name: 'get_plan_status', arguments: { planId: 'plan-123' } } });
        assert.equal(done.result.structuredContent.status, 'completed');

        const fileOnly = await invoke({
            jsonrpc: '2.0', id: 9, method: 'tools/call',
            params: { name: 'propose_plan', arguments: { summary: 'Add hook', steps: [], fileEdits: [{ path: 'hooks/pre-deploy.ps1', content: 'Write-Host ready', reason: 'Add hook' }] } }
        });
        assert.equal(fileOnly.result.structuredContent.status, 'pending-approval');
        assert.equal(host.posted[1].steps.length, 0);
        assert.deepEqual(host.posted[1].fileEdits, [{ path: 'hooks/pre-deploy.ps1', content: 'Write-Host ready', reason: 'Add hook' }]);
        stateRef.state.copilot.plan = null;

        const rejected = await invoke({
            jsonrpc: '2.0', id: 8, method: 'tools/call',
            params: { name: 'propose_plan', arguments: { summary: 'Bad', steps: [{ actionId: 'not-real', reason: 'x' }] } }
        });
        assert.equal(rejected.result.isError, true);
        assert.match(rejected.result.content[0].text, /Unknown action/);
    } finally {
        await new Promise((resolve) => host.server.close(resolve));
        fs.rmSync(handshake.dir, { recursive: true, force: true });
    }
});

test('read_repository_file reads contained repository text files through the host bridge', async () => {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'mcp-repo-'));
    const originalToken = process.env.ALM4DATAVERSE_MCP_BRIDGE_TOKEN;
    let host;
    let handshake;
    try {
        fs.mkdirSync(path.join(root, 'hooks'), { recursive: true });
        const fullContent = 'param(\r\n    [string]$Environment\r\n)\r\nWrite-Host $Environment\r\n';
        fs.writeFileSync(path.join(root, 'hooks', 'pre-deploy.ps1'), fullContent);
        fs.writeFileSync(path.join(root, 'binary.bin'), Buffer.from([1, 0, 2, 3]));
        const stateRef = {
            repositoryRoot: root,
            state: {
                assistant: { enabled: true, surface: 'Test', context: {}, actions: [] },
                copilot: { plan: null, lastPlan: null, mcpResult: null }
            }
        };
        host = await startHost(stateRef);
        handshake = setupTempHandshake(host.port);
        const invoke = instrumentedHandler(handshake.file);
        await invoke({ jsonrpc: '2.0', id: 1, method: 'initialize', params: {} });

        process.env.ALM4DATAVERSE_MCP_BRIDGE_TOKEN = 'bridge-token';
        const read = await invoke({
            jsonrpc: '2.0', id: 2, method: 'tools/call',
            params: { name: 'read_repository_file', arguments: { path: './hooks\\pre-deploy.ps1' } }
        });
        assert.deepEqual(read.result.structuredContent, { path: 'hooks/pre-deploy.ps1', content: fullContent });
        assert.equal(JSON.stringify(read).includes('bridge-token'), false);

        const escape = await invoke({
            jsonrpc: '2.0', id: 3, method: 'tools/call',
            params: { name: 'read_repository_file', arguments: { path: '../outside.ps1' } }
        });
        assert.equal(escape.result.isError, true);
        assert.match(escape.result.content[0].text, /inside the repository/);

        const binary = await invoke({
            jsonrpc: '2.0', id: 4, method: 'tools/call',
            params: { name: 'read_repository_file', arguments: { path: 'binary.bin' } }
        });
        assert.equal(binary.result.isError, true);
        assert.match(binary.result.content[0].text, /not text/);

        process.env.ALM4DATAVERSE_MCP_BRIDGE_TOKEN = '';
        const unavailable = await invoke({
            jsonrpc: '2.0', id: 5, method: 'tools/call',
            params: { name: 'read_repository_file', arguments: { path: 'hooks/pre-deploy.ps1' } }
        });
        assert.equal(unavailable.result.isError, true);
        assert.match(unavailable.result.content[0].text, /not available on this screen/);
    } finally {
        if (originalToken === undefined) {
            delete process.env.ALM4DATAVERSE_MCP_BRIDGE_TOKEN;
        } else {
            process.env.ALM4DATAVERSE_MCP_BRIDGE_TOKEN = originalToken;
        }
        if (host) await new Promise((resolve) => host.server.close(resolve));
        if (handshake) fs.rmSync(handshake.dir, { recursive: true, force: true });
        fs.rmSync(root, { recursive: true, force: true });
    }
});

test('HTTP MCP endpoint accepts loopback JSON-RPC with a bearer token and rejects unsafe requests', async () => {
    const stateRef = {
        state: {
            assistant: { enabled: true, surface: 'Project dashboard', context: { branch: 'develop' }, actions: [{ id: 'export-1', title: 'Start EXPORT', summary: 'Starts export.', risk: 'normal', requiresConfirmation: false }] },
            copilot: { plan: null, lastPlan: null, mcpResult: null }
        }
    };
    const host = await startHost(stateRef);
    const handshake = setupTempHandshake(host.port);
    const bridge = await startHttpBridge({ handshakePath: handshake.file, token: 'http-mcp-token', port: 0, write: () => {} });
    const endpoint = bridge.url;
    const post = (body, headers = {}) => fetch(endpoint, {
        method: 'POST',
        headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json, text/event-stream',
            'Authorization': 'Bearer http-mcp-token',
            ...headers
        },
        body: typeof body === 'string' ? body : JSON.stringify(body)
    });
    try {
        assert.match(endpoint, /^http:\/\/127\.0\.0\.1:\d+\/mcp$/);

        assert.equal((await fetch(endpoint, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' })).status, 401);
        assert.equal((await fetch(endpoint, { method: 'GET', headers: { Authorization: 'Bearer http-mcp-token' } })).status, 405);
        assert.equal((await post({ jsonrpc: '2.0', id: 1, method: 'ping' }, { Origin: 'https://evil.example' })).status, 403);
        assert.equal((await post('{broken')).status, 400);
        assert.equal((await fetch(endpoint.replace('/mcp', '/other'), { method: 'POST', headers: { Authorization: 'Bearer http-mcp-token' }, body: '{}' })).status, 404);

        let response = await post({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18' } });
        assert.equal(response.status, 200);
        let payload = await response.json();
        assert.equal(payload.result.serverInfo.name, 'alm4dataverse-setup');
        assert.match(payload.result.instructions, /user must approve/i);

        response = await post({ jsonrpc: '2.0', id: 2, method: 'tools/list' });
        payload = await response.json();
        const names = payload.result.tools.map((tool) => tool.name);
        assert.deepEqual(names, ['get_setup_context', 'list_actions', 'read_repository_file', 'propose_plan', 'get_plan_status']);
        assert.equal(names.some((name) => /execute|approve/i.test(name)), false);

        response = await post({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'get_setup_context', arguments: {} } });
        payload = await response.json();
        assert.match(payload.result.content[0].text, /Project dashboard/);
        assert.equal(payload.result.structuredContent.context.branch, 'develop');
        assert.equal(JSON.stringify(payload).includes('http-mcp-token'), false);

        response = await post({ jsonrpc: '2.0', method: 'notifications/initialized' });
        assert.equal(response.status, 202);
    } finally {
        await bridge.close();
        await new Promise((resolve) => host.server.close(resolve));
        fs.rmSync(handshake.dir, { recursive: true, force: true });
    }
});

test('MCP bridge rejects missing, non-loopback and disabled-session connections', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mcp-bridge-'));
    try {
        assert.throws(() => readHandshake(path.join(dir, 'missing.json')), /not running/);
        const remote = path.join(dir, 'remote.json');
        fs.writeFileSync(remote, JSON.stringify({ url: 'http://example.test/?token=t', token: 't' }));
        assert.throws(() => readHandshake(remote), /not loopback/);
        const local = path.join(dir, 'local.json');
        fs.writeFileSync(local, JSON.stringify({ url: 'http://127.0.0.1:1/?token=t', token: 't' }));
        assert.equal(readHandshake(local).baseUrl, 'http://127.0.0.1:1');

        const stateRef = { state: { assistant: { enabled: false }, copilot: { plan: null, lastPlan: null, mcpResult: null } } };
        const host = await startHost(stateRef);
        const handshake = setupTempHandshake(host.port);
        try {
            const invoke = instrumentedHandler(handshake.file);
            await invoke({ jsonrpc: '2.0', id: 1, method: 'initialize', params: {} });
            const result = await invoke({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'get_setup_context', arguments: {} } });
            assert.equal(result.result.isError, true);
            assert.match(result.result.content[0].text, /not enabled/i);
        } finally {
            await new Promise((resolve) => host.server.close(resolve));
            fs.rmSync(handshake.dir, { recursive: true, force: true });
        }
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
});

