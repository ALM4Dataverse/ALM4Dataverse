import assert from 'node:assert/strict';
import test from 'node:test';
import plugin from '../../copy-to-your-repo/static-analysis/eslint/eslint-plugin-alm4dataverse.mjs';

const literal = (value) => ({ type: 'Literal', value });
const identifier = (name) => ({ type: 'Identifier', name });
const template = (quasis, expressions = []) => ({
    type: 'TemplateLiteral',
    quasis: quasis.map((value) => ({ type: 'TemplateElement', value: { cooked: value, raw: value } })),
    expressions,
});
const binary = (left, right, operator = '+') => ({ type: 'BinaryExpression', operator, left, right });
const call = (callee, args = []) => ({ type: 'CallExpression', callee, arguments: args });
const member = (object, property) => ({
    type: 'MemberExpression',
    computed: false,
    object,
    property: identifier(property),
});

function attachParents(node, parent = null) {
    if (!node || typeof node !== 'object') return;
    if (Array.isArray(node)) {
        for (const child of node) attachParents(child, parent);
        return;
    }
    if (typeof node.type === 'string') {
        if (parent) node.parent = parent;
        for (const [key, value] of Object.entries(node)) {
            if (key === 'parent') continue;
            if (value && typeof value === 'object') attachParents(value, node);
        }
    }
}

function runRule(ruleName, rootNode, options = null) {
    const root = rootNode;
    attachParents(root);
    const reports = [];
    const context = {
        options: options ? [options] : [],
        report(descriptor) {
            reports.push(descriptor);
        },
    };
    const visitors = plugin.rules[ruleName].create(context);
    function visit(node) {
        if (!node || typeof node !== 'object') return;
        if (Array.isArray(node)) {
            for (const child of node) visit(child);
            return;
        }
        if (typeof node.type === 'string' && typeof visitors[node.type] === 'function') {
            visitors[node.type](node);
        }
        for (const [key, value] of Object.entries(node)) {
            if (key === 'parent') continue;
            if (value && typeof value === 'object') visit(value);
        }
    }
    visit(root);
    return reports;
}

test('fetchxml rule reports dynamic template values in FetchXML markup', () => {
    const root = template(
        ["<fetch><entity name='account'><filter><condition attribute='name' operator='eq' value='", "'/></filter></entity></fetch>"],
        [identifier('userInput')],
    );
    const reports = runRule('no-unsafe-fetchxml', root);
    assert.equal(reports.length, 1);
    assert.equal(reports[0].messageId, 'unsafeFetchXml');
});

test('fetchxml rule accepts static FetchXML and recognized sanitizers', () => {
    const staticQuery = template(["<fetch><entity name='account'/></fetch>"]);
    assert.equal(runRule('no-unsafe-fetchxml', staticQuery).length, 0);

    const escaped = template(
        ["<fetch><condition value='", "'/></fetch>"],
        [call(identifier('escapeFetchXml'), [identifier('value')])],
    );
    assert.equal(runRule('no-unsafe-fetchxml', escaped).length, 0);
    assert.equal(runRule('no-unsafe-fetchxml', escaped, { sanitizers: ['customEscaper'] }).length, 1);

    const custom = template(
        ["<fetch><condition value='", "'/></fetch>"],
        [call(identifier('customEscaper'), [identifier('value')])],
    );
    assert.equal(runRule('no-unsafe-fetchxml', custom, { sanitizers: ['customEscaper'] }).length, 0);
});

test('fetchxml rule reports binary concatenation and accepts numeric coercion', () => {
    const concatenated = binary(
        binary(literal('<fetch><condition value="'), identifier('value')),
        literal('"/></fetch>'),
    );
    assert.equal(runRule('no-unsafe-fetchxml', concatenated).length, 1);

    const coerced = template(
        ["<fetch><condition value='", "'/></fetch>"],
        [call(identifier('Number'), [identifier('value')])],
    );
    assert.equal(runRule('no-unsafe-fetchxml', coerced).length, 0);
});

test('fetchxml rule accepts non-query strings and reports concat chains once', () => {
    assert.equal(runRule('no-unsafe-fetchxml', template(['hello ', ''], [identifier('name')])).length, 0);

    const chain = call(member(call(member(literal('<fetch><entity name="'), 'concat'), [identifier('table')]), 'concat'), [
        literal('"/></fetch>'),
    ]);
    assert.equal(runRule('no-unsafe-fetchxml', chain).length, 1);
});

test('odata rule reports dynamic query options and not plain strings', () => {
    const filter = template(["?$select=name&$filter=name eq '", "'"], [identifier('name')]);
    assert.equal(runRule('no-unsafe-odata-query', filter).length, 1);

    const plain = template(['hello ', ''], [identifier('name')]);
    assert.equal(runRule('no-unsafe-odata-query', plain).length, 0);
});

test('odata rule does not treat encodeURIComponent alone as a string literal escaping', () => {
    const filter = template(
        ["?$select=name&$filter=name eq '", "'"],
        [call(identifier('encodeURIComponent'), [identifier('name')])],
    );
    const reports = runRule('no-unsafe-odata-query', filter);
    assert.equal(reports.length, 1);
    assert.equal(reports[0].messageId, 'unsafeOData');
});

test('odata rule accepts OData helpers, numeric coercion and reports URL interpolation', () => {
    const escaped = template(
        ['?$select=name&$filter=name eq ', ''],
        [call(identifier('escapeODataValue'), [identifier('name')])],
    );
    assert.equal(runRule('no-unsafe-odata-query', escaped).length, 0);

    const numeric = template(['?$top=', ''], [call(identifier('Number'), [identifier('count')])]);
    assert.equal(runRule('no-unsafe-odata-query', numeric).length, 0);

    const apiUrl = template(['/_api/accounts(', ')'], [identifier('recordId')]);
    assert.equal(runRule('no-unsafe-odata-query', apiUrl).length, 1);

    const dataUrl = binary(literal('/api/data/v9.2/'), identifier('tableName'));
    assert.equal(runRule('no-unsafe-odata-query', dataUrl).length, 1);
});

test('odata rule reports binary concatenation and supports custom sanitizer names', () => {
    const filter = binary(
        literal("?$filter=name eq '"),
        binary(identifier('name'), literal("'")),
    );
    assert.equal(runRule('no-unsafe-odata-query', filter).length, 1);

    const custom = template(
        ["?$filter=name eq '", "'"],
        [call(member(identifier('odata'), 'escape'), [identifier('name')])],
    );
    assert.equal(runRule('no-unsafe-odata-query', custom, { sanitizers: ['escape'] }).length, 0);
});

test('rule metadata documents both rule names and messages', () => {
    assert.deepEqual(Object.keys(plugin.rules).sort(), ['no-unsafe-fetchxml', 'no-unsafe-odata-query']);
    assert.equal(plugin.rules['no-unsafe-fetchxml'].meta.schema[0].properties.sanitizers.type, 'array');
    assert.match(plugin.rules['no-unsafe-odata-query'].meta.messages.unsafeOData, /OData/);
});
