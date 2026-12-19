import test from 'node:test';
import assert from 'node:assert/strict';

import { FakeBackend, createProtocolHandler } from '../sidecar.mjs';
import { startSidecar } from '../support/helpers.mjs';

function createHandlerWithFake(environment = {}) {
    const output = [];
    const backend = new FakeBackend({
        env: environment,
        emit: (payload) => output.push(payload)
    });
    const handler = createProtocolHandler({
        backend,
        write: (line) => output.push(JSON.parse(line))
    });
    return { backend, handler, output };
}

test('fake backend returns scripted replies and plans from the first action id', async () => {
    const { handler, output } = createHandlerWithFake();
    await handler.start();
    await handler.handleLine(JSON.stringify({
        type: 'configure',
        context: { screen: 'setup' },
        actions: [{ id: 'action.one' }, { id: 'action.two' }],
        model: 'fake-model'
    }));
    await handler.handleLine(JSON.stringify({
        type: 'chat',
        requestId: 'r1',
        message: 'FAKE:hello world'
    }));
    await handler.handleLine(JSON.stringify({
        type: 'chat',
        requestId: 'r2',
        message: 'PLAN'
    }));

    assert.deepEqual(output.filter((line) => line.type === 'reply'), [
        { type: 'reply', requestId: 'r1', text: 'hello world' },
        {
            type: 'reply',
            requestId: 'r2',
            text: 'Proposed a plan for review.',
            plan: {
                summary: 'Proposed plan',
                steps: [{ actionId: 'action.one', reason: 'Requested by user.' }]
            }
        }
    ]);

    await handler.handleLine(JSON.stringify({
        type: 'configure',
        context: {},
        actions: [],
        model: 'fake-model'
    }));
    await handler.handleLine(JSON.stringify({
        type: 'chat',
        requestId: 'r3',
        message: 'PLAN'
    }));
    const noPlanReply = output.at(-1);
    assert.deepEqual(noPlanReply, {
        type: 'reply',
        requestId: 'r3',
        text: 'No actions are available to plan.'
    });
    assert.equal('plan' in noPlanReply, false);

    await handler.handleLine(JSON.stringify({
        type: 'chat',
        requestId: 'r4',
        message: 'FAKE_REPLY:second script'
    }));
    assert.deepEqual(output.at(-1), {
        type: 'reply',
        requestId: 'r4',
        text: 'second script'
    });
});

test('models request lists authenticated models and returns none for BYOK', async () => {
    const { handler, output } = createHandlerWithFake();
    await handler.start();
    await handler.handleLine(JSON.stringify({ type: 'models', requestId: 'm1' }));
    assert.deepEqual(output.find((line) => line.type === 'models'), {
        type: 'models',
        requestId: 'm1',
        models: [
            { id: 'auto', name: 'Auto' },
            { id: 'fake-model', name: 'Fake Model' }
        ]
    });

    const byok = createHandlerWithFake({ ALM4DATAVERSE_COPILOT_SOURCE: 'byok' });
    await byok.handler.start();
    await byok.handler.handleLine(JSON.stringify({ type: 'models', requestId: 'm2' }));
    assert.deepEqual(byok.output.find((line) => line.type === 'models'), {
        type: 'models',
        requestId: 'm2',
        models: []
    });
});

test('fake backend reports unauthenticated status and rejects chat', async () => {
    const { handler, output } = createHandlerWithFake({ COPILOT_SIDECAR_FAKE_AUTH: '0' });
    await handler.start();
    await handler.handleLine(JSON.stringify({
        type: 'configure',
        context: {},
        actions: [],
        model: 'fake-model'
    }));
    await handler.handleLine(JSON.stringify({
        type: 'chat',
        requestId: 'r1',
        message: 'FAKE:hello'
    }));

    assert.equal(output.filter((line) => line.type === 'status' && line.authenticated === false).length >= 1, true);
    const error = output.find((line) => line.type === 'error');
    assert.equal(error.requestId, 'r1');
    assert.equal(error.code, 'not-authenticated');
    assert.match(error.message, /not signed in/i);
});

test('fake backend reset clears conversation state', async () => {
    const { backend, handler } = createHandlerWithFake();
    await handler.start();
    await backend.configure({ context: {}, actions: [], model: undefined });
    await backend.chat({ requestId: 'r1', message: 'FAKE:first' });
    assert.equal(backend.conversation.length, 2);
    await handler.handleLine(JSON.stringify({ type: 'reset' }));
    assert.equal(backend.conversation.length, 0);
});

test('sidecar process frames JSON lines across chunks and serializes replies', async (t) => {
    const sidecar = startSidecar();
    t.after(() => sidecar.child.kill());

    const configure = JSON.stringify({
        type: 'configure',
        context: { screen: 'setup' },
        actions: [{ id: 'action.one' }],
        model: 'fake-model'
    }) + '\n';
    sidecar.sendRaw(configure.slice(0, 17));
    sidecar.sendRaw(configure.slice(17));

    sidecar.sendRaw(
        JSON.stringify({ type: 'chat', requestId: 'r1', message: 'FAKE:first' }) + '\n' +
        JSON.stringify({ type: 'chat', requestId: 'r2', message: 'FAKE:second' }) + '\n'
    );

    const first = await sidecar.waitForLine((line) => line.requestId === 'r1');
    const second = await sidecar.waitForLine((line) => line.requestId === 'r2');
    assert.deepEqual(first, { type: 'reply', requestId: 'r1', text: 'first' });
    assert.deepEqual(second, { type: 'reply', requestId: 'r2', text: 'second' });

    sidecar.send({ type: 'shutdown' });
    const exit = await sidecar.waitForExit();
    assert.equal(exit.code, 0);
});

test('sidecar process ignores malformed input and stays usable', async (t) => {
    const sidecar = startSidecar();
    t.after(() => sidecar.child.kill());

    sidecar.sendRaw('{broken json\n');
    sidecar.sendRaw('[1,2,3]\n');
    sidecar.sendRaw('\n');
    sidecar.send({ type: 'chat', message: 'FAKE:no request id' });
    sidecar.send({ type: 'configure', context: {}, actions: [] });
    sidecar.send({ type: 'chat', requestId: 'r-ok', message: 'FAKE:still here' });

    const reply = await sidecar.waitForLine((line) => line.requestId === 'r-ok');
    assert.deepEqual(reply, { type: 'reply', requestId: 'r-ok', text: 'still here' });

    sidecar.send({ type: 'chat', requestId: 'r-missing', message: 42 });
    const error = await sidecar.waitForLine((line) => line.requestId === 'r-missing');
    assert.equal(error.type, 'error');
    assert.equal(error.code, 'invalid-request');

    sidecar.send({ type: 'shutdown' });
    const exit = await sidecar.waitForExit();
    assert.equal(exit.code, 0);
});

test('sidecar process reports missing auth in fake mode', async (t) => {
    const sidecar = startSidecar({ COPILOT_SIDECAR_FAKE_AUTH: '0' });
    t.after(() => sidecar.child.kill());

    const status = await sidecar.waitForLine((line) => line.type === 'status');
    assert.equal(status.authenticated, false);
    assert.equal(typeof status.message, 'string');
    assert.ok(status.message.length > 0);

    sidecar.send({ type: 'configure', context: {}, actions: [] });
    sidecar.send({ type: 'chat', requestId: 'r1', message: 'FAKE:hello' });
    const error = await sidecar.waitForLine((line) => line.requestId === 'r1');
    assert.equal(error.type, 'error');
    assert.equal(error.code, 'not-authenticated');

    sidecar.send({ type: 'shutdown' });
    const exit = await sidecar.waitForExit();
    assert.equal(exit.code, 0);
});

test('sidecar process exits cleanly on shutdown and on stdin close', async (t) => {
    const sidecar = startSidecar();
    t.after(() => sidecar.child.kill());
    sidecar.send({ type: 'shutdown' });
    const exit = await sidecar.waitForExit();
    assert.equal(exit.code, 0);

    const eofSidecar = startSidecar();
    t.after(() => eofSidecar.child.kill());
    eofSidecar.child.stdin.end();
    const eofExit = await eofSidecar.waitForExit();
    assert.equal(eofExit.code, 0);
});
