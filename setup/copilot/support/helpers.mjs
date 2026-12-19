import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const sidecarPath = path.resolve(
    path.dirname(fileURLToPath(import.meta.url)),
    '..',
    'sidecar.mjs'
);

export function delay(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
}

export function startSidecar(environment = {}) {
    const child = spawn(process.execPath, [sidecarPath], {
        env: {
            ...process.env,
            COPILOT_SIDECAR_FAKE: '1',
            ...environment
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
        let newlineIndex;
        while ((newlineIndex = buffer.indexOf('\n')) >= 0) {
            const line = buffer.slice(0, newlineIndex).trim();
            buffer = buffer.slice(newlineIndex + 1);
            if (!line) {
                continue;
            }
            const parsed = JSON.parse(line);
            lines.push(parsed);
            for (const waiter of [...waiters]) {
                if (waiter.predicate(parsed)) {
                    waiters.splice(waiters.indexOf(waiter), 1);
                    waiter.resolve(parsed);
                }
            }
        }
    });
    child.stderr.setEncoding('utf8');
    child.stderr.on('data', (chunk) => stderr.push(chunk));

    const exitPromise = new Promise((resolve) => {
        child.on('exit', (code, signal) => resolve({ code, signal }));
    });

    function waitForLine(predicate, timeoutMs = 5000) {
        const existing = lines.find(predicate);
        if (existing) {
            return Promise.resolve(existing);
        }
        return new Promise((resolve, reject) => {
            const waiter = {
                predicate,
                resolve: (value) => {
                    clearTimeout(timer);
                    resolve(value);
                }
            };
            const timer = setTimeout(() => {
                const index = waiters.indexOf(waiter);
                if (index >= 0) {
                    waiters.splice(index, 1);
                }
                reject(new Error(
                    `Timed out waiting for sidecar output. lines=${JSON.stringify(lines)} stderr=${JSON.stringify(stderr.join(''))}`
                ));
            }, timeoutMs);
            waiters.push(waiter);
        });
    }

    function send(message) {
        child.stdin.write(`${JSON.stringify(message)}\n`);
    }

    function sendRaw(text) {
        child.stdin.write(text);
    }

    async function waitForExit(timeoutMs = 5000) {
        let timer;
        try {
            return await Promise.race([
                exitPromise,
                new Promise((_, reject) => {
                    timer = setTimeout(
                        () => reject(new Error('Timed out waiting for sidecar exit.')),
                        timeoutMs
                    );
                })
            ]);
        } finally {
            clearTimeout(timer);
        }
    }

    return { child, lines, stderr, exitPromise, waitForLine, send, sendRaw, waitForExit };
}
