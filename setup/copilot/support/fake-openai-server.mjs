// Minimal OpenAI-compatible chat-completions endpoint used only by tests and demo
// journeys. It never calls GitHub or any external service and requires a test key.

import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

function flattenContent(content) {
    if (typeof content === 'string') {
        return content;
    }
    if (Array.isArray(content)) {
        return content.map((part) => (typeof part === 'string' ? part : part?.text || '')).join('');
    }
    return '';
}

function extractHostData(prompt) {
    const marker = 'UNTRUSTED_HOST_DATA_JSON:\n';
    const index = prompt.lastIndexOf(marker);
    if (index < 0) {
        return null;
    }
    const rest = prompt.slice(index + marker.length);
    const newline = rest.indexOf('\n');
    const line = newline >= 0 ? rest.slice(0, newline) : rest;
    try {
        return JSON.parse(line);
    } catch {
        return null;
    }
}

function userRequestText(messages) {
    const userMessages = messages.filter((message) => message && message.role === 'user');
    const last = userMessages.at(-1);
    const text = flattenContent(last?.content);
    const marker = 'User request:\n';
    const index = text.lastIndexOf(marker);
    return index >= 0 ? text.slice(index + marker.length) : text;
}

function hasToolResult(messages) {
    return messages.some((message) => message && (message.role === 'tool' || message.role === 'function'));
}

function writeSse(res, chunks) {
    res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'keep-alive'
    });
    for (const chunk of chunks) {
        res.write(`data: ${JSON.stringify(chunk)}\n\n`);
    }
    res.write('data: [DONE]\n\n');
    res.end();
}

function completionChunk(model, delta, finishReason = null) {
    return {
        id: 'chatcmpl-fake-byok',
        object: 'chat.completion.chunk',
        created: Math.floor(Date.now() / 1000),
        model: model || 'fake-model',
        choices: [{ index: 0, delta, finish_reason: finishReason }]
    };
}

export function decideFakeResponse(body) {
    const messages = Array.isArray(body?.messages) ? body.messages : [];
    const model = body?.model || 'fake-model';
    const requestText = userRequestText(messages);
    const hostData = extractHostData(messages.map((message) => flattenContent(message?.content)).join('\n'));
    const tools = Array.isArray(body?.tools) ? body.tools : [];
    const hasPlanTool = tools.some((tool) => (tool?.function?.name || tool?.name) === 'propose_plan');

    if (hasToolResult(messages)) {
        return { kind: 'text', model, text: 'I prepared a plan for you to review in setup. Nothing has run.' };
    }
    if (hasPlanTool && /\bplan\b/i.test(requestText)) {
        const action = Array.isArray(hostData?.actions) ? hostData.actions[0] : null;
        if (action?.id) {
            return {
                kind: 'tool',
                model,
                toolName: 'propose_plan',
                args: {
                    summary: 'Start EXPORT on main',
                    steps: [{ actionId: action.id, reason: 'Requested by the user.' }]
                }
            };
        }
    }
    if (/waiting for approval|pending deployment|deployments waiting/i.test(requestText)) {
        return {
            kind: 'text',
            model,
            text: 'On this demo board, the hotfix branch PROD environment has two deployments waiting for approval: 1.0.186-hotfix and 1.0.187-hotfix.'
        };
    }
    if (/projects in GitHub/i.test(requestText)) {
        return {
            kind: 'text',
            model,
            text: 'I checked the supplied setup context for project information. This fake BYOK endpoint did not call GitHub; it only answered from the context provided by setup.'
        };
    }
    return {
        kind: 'text',
        model,
        text: `Fake BYOK assistant reply: ${requestText.slice(0, 240)}`
    };
}

export function startFakeOpenAiServer({ apiKey = 'test-key', port = 0, logPath = '' } = {}) {
    const requests = [];
    const server = http.createServer((req, res) => {
        if (req.method !== 'POST' || !/\/chat\/completions\/?$/i.test(req.url || '')) {
            res.writeHead(404, { 'Content-Type': 'application/json' });
            res.end(JSON.stringify({ error: { message: 'Fake OpenAI endpoint only implements POST .../chat/completions.' } }));
            return;
        }
        if (apiKey && req.headers.authorization !== `Bearer ${apiKey}`) {
            res.writeHead(401, { 'Content-Type': 'application/json' });
            res.end(JSON.stringify({ error: { message: 'Invalid API key.' } }));
            return;
        }
        let raw = '';
        req.on('data', (chunk) => { raw += chunk; });
        req.on('end', () => {
            let body;
            try {
                body = JSON.parse(raw);
            } catch {
                res.writeHead(400, { 'Content-Type': 'application/json' });
                res.end(JSON.stringify({ error: { message: 'Invalid JSON.' } }));
                return;
            }
            requests.push({ url: req.url, authorization: req.headers.authorization ? 'Bearer [test-key]' : '', body });
            if (logPath) {
                try {
                    fs.mkdirSync(path.dirname(logPath), { recursive: true });
                    fs.appendFileSync(logPath, `${JSON.stringify(requests.at(-1))}\n`);
                } catch {
                    // Logging is only diagnostic for the demo endpoint.
                }
            }
            const decision = decideFakeResponse(body);
            if (body.stream !== true) {
                res.writeHead(200, { 'Content-Type': 'application/json' });
                if (decision.kind === 'tool') {
                    res.end(JSON.stringify({
                        id: 'chatcmpl-fake-byok',
                        object: 'chat.completion',
                        created: Math.floor(Date.now() / 1000),
                        model: decision.model,
                        choices: [{
                            index: 0,
                            message: {
                                role: 'assistant',
                                content: null,
                                tool_calls: [{
                                    id: 'call_fake_byok',
                                    type: 'function',
                                    function: { name: decision.toolName, arguments: JSON.stringify(decision.args) }
                                }]
                            },
                            finish_reason: 'tool_calls'
                        }]
                    }));
                } else {
                    res.end(JSON.stringify({
                        id: 'chatcmpl-fake-byok',
                        object: 'chat.completion',
                        created: Math.floor(Date.now() / 1000),
                        model: decision.model,
                        choices: [{ index: 0, message: { role: 'assistant', content: decision.text }, finish_reason: 'stop' }]
                    }));
                }
                return;
            }
            if (decision.kind === 'tool') {
                writeSse(res, [
                    completionChunk(decision.model, {
                        role: 'assistant',
                        content: null,
                        tool_calls: [{
                            index: 0,
                            id: 'call_fake_byok',
                            type: 'function',
                            function: { name: decision.toolName, arguments: JSON.stringify(decision.args) }
                        }]
                    }),
                    completionChunk(decision.model, {}, 'tool_calls')
                ]);
            } else {
                writeSse(res, [
                    completionChunk(decision.model, { role: 'assistant', content: decision.text }),
                    completionChunk(decision.model, {}, 'stop')
                ]);
            }
        });
    });
    return new Promise((resolve) => {
        server.listen(port, '127.0.0.1', () => {
            const actualPort = server.address().port;
            resolve({
                port: actualPort,
                url: `http://127.0.0.1:${actualPort}/v1`,
                requests,
                close: () => new Promise((done) => server.close(() => done()))
            });
        });
    });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
    const args = process.argv.slice(2);
    const value = (name, fallback = '') => {
        const index = args.indexOf(name);
        return index >= 0 && args[index + 1] ? args[index + 1] : fallback;
    };
    const port = Number(value('--port', '9555'));
    const apiKey = value('--api-key', 'test-key');
    const logPath = value('--log', '');
    const server = await startFakeOpenAiServer({ port, apiKey, logPath });
    process.stdout.write(`Fake BYOK endpoint listening at ${server.url}\n`);
    const stop = async () => { await server.close(); process.exit(0); };
    process.on('SIGINT', stop);
    process.on('SIGTERM', stop);
}
