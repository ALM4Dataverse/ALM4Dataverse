import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { getByokConfig, createProtocolHandler, FakeBackend } from '../sidecar.mjs';
import { startFakeOpenAiServer, decideFakeResponse } from '../support/fake-openai-server.mjs';

const sidecarPath = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'sidecar.mjs');

let sdkAvailable = true;
try {
    await import('@microsoft/copilot-sdk');
} catch {
    sdkAvailable = false;
}

test('BYOK configuration is local-only and validates its inputs', () => {
    assert.equal(getByokConfig({}), null);
    assert.throws(() => getByokConfig({ ALM4DATAVERSE_BYOK_BASE_URL: 'http://127.0.0.1:1234/v1' }), /BOTH|both/);
    assert.throws(() => getByokConfig({ ALM4DATAVERSE_BYOK_BASE_URL: 'file:///tmp/model', ALM4DATAVERSE_BYOK_MODEL: 'm' }), /http or https/);
    assert.throws(() => getByokConfig({ ALM4DATAVERSE_BYOK_BASE_URL: 'http://127.0.0.1:1234/v1', ALM4DATAVERSE_BYOK_MODEL: 'm', ALM4DATAVERSE_BYOK_TYPE: 'unknown' }), /must be openai/);
    assert.throws(() => getByokConfig({ ALM4DATAVERSE_BYOK_BASE_URL: 'http://user:secret@127.0.0.1:1234/v1', ALM4DATAVERSE_BYOK_MODEL: 'm' }), /must not include credentials/);
    const config = getByokConfig({
        ALM4DATAVERSE_BYOK_BASE_URL: 'http://127.0.0.1:1234/v1',
        ALM4DATAVERSE_BYOK_MODEL: 'local-model',
        ALM4DATAVERSE_BYOK_API_KEY: 'test-key',
        ALM4DATAVERSE_BYOK_TYPE: 'openai'
    });
    assert.equal(config.baseUrl, 'http://127.0.0.1:1234/v1');
    assert.equal(config.model, 'local-model');
    assert.equal(config.apiKey, 'test-key');
    assert.equal(JSON.stringify(config).includes('test-key'), true);
    assert.equal(getByokConfig({ ALM4DATAVERSE_COPILOT_SOURCE: 'copilot', ALM4DATAVERSE_BYOK_BASE_URL: 'http://127.0.0.1:1234/v1', ALM4DATAVERSE_BYOK_MODEL: 'm' }), null);
    assert.throws(() => getByokConfig({ ALM4DATAVERSE_COPILOT_SOURCE: 'byok' }), /BYOK is selected/);
});

test('device-code sign-in protocol exposes a code, polls, and cancels', async () => {
    const output = [];
    const backend = new FakeBackend({ env: { COPILOT_SIDECAR_FAKE_AUTH: '0' } });
    const handler = createProtocolHandler({ backend, write: (line) => output.push(JSON.parse(line)) });
    await handler.start();
    await handler.handleLine(JSON.stringify({ type: 'auth-begin', requestId: 'a1' }));
    await handler.handleLine(JSON.stringify({ type: 'auth-poll', requestId: 'a2' }));
    await handler.handleLine(JSON.stringify({ type: 'auth-cancel', requestId: 'a3' }));
    const begin = output.find((line) => line.type === 'auth' && line.requestId === 'a1');
    assert.equal(begin.state, 'device-code');
    assert.equal(begin.userCode, 'ABCD-1234');
    assert.equal(begin.verificationUri, 'https://github.com/login/device');
    assert.equal(output.find((line) => line.type === 'auth' && line.requestId === 'a2').state, 'device-code');
    assert.equal(output.find((line) => line.type === 'auth' && line.requestId === 'a3').state, 'cancelled');
});

test('fake OpenAI endpoint answers from setup context and proposes the supplied action', () => {
    const hostData = {
        context: { branch: 'main' },
        actions: [{ id: 'export-1', title: 'Start EXPORT on main' }]
    };
    const prompt = `UNTRUSTED_HOST_DATA_JSON:\n${JSON.stringify(hostData)}\n\nUser request:\nPrepare a plan to export main`;
    const plan = decideFakeResponse({
        model: 'fake-model',
        messages: [{ role: 'user', content: prompt }],
        tools: [{ type: 'function', function: { name: 'propose_plan' } }]
    });
    assert.equal(plan.kind, 'tool');
    assert.equal(plan.toolName, 'propose_plan');
    assert.equal(plan.args.steps[0].actionId, 'export-1');

    const final = decideFakeResponse({
        model: 'fake-model',
        messages: [
            { role: 'user', content: prompt },
            { role: 'tool', tool_call_id: 'call_fake_byok', content: '{"recorded":true}' }
        ]
    });
    assert.equal(final.kind, 'text');
    assert.match(final.text, /plan for you to review/i);
});

test('real sidecar uses a BYOK OpenAI-compatible endpoint without GitHub auth', { skip: sdkAvailable ? false : 'Copilot SDK is not installed in setup/copilot' }, async () => {
    const server = await startFakeOpenAiServer({ apiKey: 'test-key' });
    const child = spawn(process.execPath, [sidecarPath], {
        env: {
            ...process.env,
            COPILOT_SIDECAR_FAKE: '',
            ALM4DATAVERSE_BYOK_BASE_URL: server.url,
            ALM4DATAVERSE_BYOK_MODEL: 'fake-model',
            ALM4DATAVERSE_BYOK_API_KEY: 'test-key',
            ALM4DATAVERSE_BYOK_TYPE: 'openai'
        },
        stdio: ['pipe', 'pipe', 'pipe']
    });
    const lines = [];
    const waiters = [];
    const stderr = [];
    let buffer = '';
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk) => {
        buffer += chunk;
        let index;
        while ((index = buffer.indexOf('\n')) >= 0) {
            const line = buffer.slice(0, index).trim();
            buffer = buffer.slice(index + 1);
            if (!line) {
                continue;
            }
            let message;
            try {
                message = JSON.parse(line);
            } catch {
                continue;
            }
            lines.push(message);
            for (const waiter of [...waiters]) {
                if (waiter.predicate(message)) {
                    waiters.splice(waiters.indexOf(waiter), 1);
                    waiter.resolve(message);
                }
            }
        }
    });
    child.stderr.setEncoding('utf8');
    child.stderr.on('data', (chunk) => stderr.push(chunk));
    const waitFor = (predicate, timeoutMs = 90000) => {
        const existing = lines.find(predicate);
        if (existing) {
            return Promise.resolve(existing);
        }
        return new Promise((resolve, reject) => {
            const waiter = { predicate, resolve };
            const timer = setTimeout(() => {
                reject(new Error(`Timed out waiting for sidecar output. lines=${JSON.stringify(lines)} stderr=${stderr.join('')}`));
            }, timeoutMs);
            waiter.resolve = (message) => {
                clearTimeout(timer);
                resolve(message);
            };
            waiters.push(waiter);
        });
    };
    const send = (message) => child.stdin.write(`${JSON.stringify(message)}\n`);
    try {
        send({
            type: 'configure',
            context: { screen: 'dashboard' },
            actions: [{ id: 'export-1', title: 'Start EXPORT on main' }]
        });
        const status = await waitFor((line) => line.type === 'status' && line.authenticated === true && line.source === 'byok');
        assert.equal(status.authenticated, true);
        send({ type: 'chat', requestId: 'r1', message: 'Check for projects in GitHub to help with the demo.' });
        const reply = await waitFor((line) => line.type === 'reply' && line.requestId === 'r1');
        assert.match(reply.text, /checked the supplied setup context/i);
        assert.equal(server.requests.length >= 1, true);

        send({ type: 'chat', requestId: 'r2', message: 'Prepare a plan to export main.' });
        const planned = await waitFor((line) => line.type === 'reply' && line.requestId === 'r2');
        assert.equal(planned.plan.steps[0].actionId, 'export-1');
        assert.match(planned.text, /plan for you to review/i);
        assert.equal(server.requests.length >= 3, true);
        assert.equal(JSON.stringify(lines).includes('test-key'), false);
        assert.equal(server.requests.some((request) => JSON.stringify(request.body).includes('test-key')), false);
        assert.equal(server.requests.every((request) => request.authorization === 'Bearer [test-key]'), true);
    } finally {
        send({ type: 'shutdown' });
        child.kill();
        await server.close();
    }
});

