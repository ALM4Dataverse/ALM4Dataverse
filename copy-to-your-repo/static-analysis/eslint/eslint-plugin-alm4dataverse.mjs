/**
 * ESLint rules for Dataverse query construction in ALM4Dataverse recommended static analysis.
 *
 * These rules target string construction rather than ESLint's full data-flow graph.
 * Power Platform scripts usually assemble FetchXML and OData literals with template
 * strings or concatenation, so reporting dynamic values in those literals gives fast
 * feedback in editors and CI without type-aware analysis.
 */

const FETCHXML_MARKERS = /(?:<fetch[\s>]|<\/fetch\s*>|\?fetchxml=|<entity[\s>]|<attribute[\s>]|<condition[\s>]|<filter[\s>]|<link-entity[\s>])/i;
const ODATA_MARKERS = /(?:\$filter\b|\$orderby\b|\$select\b|\$expand\b|\$apply\b|\$top\b|\/_api\/|\/api\/data\/)/i;
const NUMERIC_COERCIONS = new Set(['Boolean', 'Number', 'parseFloat', 'parseInt']);

/** @type {(kind: 'fetchxml' | 'odata') => import('eslint').Rule.RuleModule} */
function createRule(kind) {
    const isFetchXml = kind === 'fetchxml';
    const defaultSanitizers = isFetchXml
        ? ['encodeXml', 'escapeFetchXml', 'escapeFetchXmlValue', 'escapeXml']
        : ['encodeOData', 'escapeOData', 'escapeODataString', 'escapeODataValue'];

    return {
        meta: {
            type: 'problem',
            docs: {
                description: isFetchXml
                    ? 'Disallow dynamic values interpolated into FetchXML query strings without escaping.'
                    : 'Disallow dynamic values interpolated into OData query strings without escaping.',
            },
            schema: [
                {
                    type: 'object',
                    properties: {
                        sanitizers: {
                            type: 'array',
                            items: { type: 'string' },
                            uniqueItems: true,
                        },
                    },
                    additionalProperties: false,
                },
            ],
            messages: {
                unsafeFetchXml: 'Avoid interpolating dynamic values into FetchXML without escaping. XML-escape string values, validate entity, attribute and operator names against an allowlist, or use fixed queries. Wrap trusted escaping helpers in a named sanitizer.',
                unsafeOData: 'Avoid interpolating dynamic values into OData query options without escaping. Double single quotes and URL-encode string values, validate table and column names against an allowlist, or use fixed queries. Wrap trusted escaping helpers in a named sanitizer.',
            },
        },
        create(context) {
            const options = (context.options && context.options[0]) || {};
            const sanitizers = new Set(
                Array.isArray(options.sanitizers) && options.sanitizers.length > 0
                    ? options.sanitizers
                    : defaultSanitizers,
            );

            function staticString(node) {
                if (!node) return null;
                if (node.type === 'Literal' && typeof node.value === 'string') return node.value;
                if (node.type === 'TemplateLiteral' && (!node.expressions || node.expressions.length === 0)) {
                    return (node.quasis || [])
                        .map((quasi) => (quasi.value && (quasi.value.cooked ?? quasi.value.raw)) || '')
                        .join('');
                }
                if (node.type === 'BinaryExpression' && node.operator === '+') {
                    const left = staticString(node.left);
                    const right = staticString(node.right);
                    if (left !== null && right !== null) return left + right;
                }
                return null;
            }

            function calleeName(callee) {
                if (!callee) return null;
                if (callee.type === 'Identifier') return callee.name;
                if (callee.type === 'MemberExpression' && !callee.computed && callee.property && callee.property.type === 'Identifier') {
                    return callee.property.name;
                }
                return null;
            }

            function isSafeValue(node) {
                if (!node) return true;
                if (staticString(node) !== null) return true;
                if (node.type === 'TSAsExpression' || node.type === 'TSTypeAssertion' || node.type === 'TSNonNullExpression' || node.type === 'ChainExpression') {
                    return isSafeValue(node.expression);
                }
                if (node.type === 'CallExpression') {
                    const name = calleeName(node.callee);
                    return Boolean(name && (sanitizers.has(name) || NUMERIC_COERCIONS.has(name)));
                }
                if (node.type === 'ConditionalExpression') {
                    return isSafeValue(node.consequent) && isSafeValue(node.alternate);
                }
                if (node.type === 'LogicalExpression') {
                    return isSafeValue(node.left) && isSafeValue(node.right);
                }
                return false;
            }

            function collectParts(node, parts) {
                if (!node) return;
                if (node.type === 'BinaryExpression' && node.operator === '+') {
                    collectParts(node.left, parts);
                    collectParts(node.right, parts);
                    return;
                }
                if (
                    node.type === 'CallExpression' &&
                    node.callee &&
                    node.callee.type === 'MemberExpression' &&
                    !node.callee.computed &&
                    node.callee.property &&
                    node.callee.property.type === 'Identifier' &&
                    node.callee.property.name === 'concat'
                ) {
                    collectParts(node.callee.object, parts);
                    for (const argument of node.arguments || []) collectParts(argument, parts);
                    return;
                }
                if (node.type === 'TemplateLiteral') {
                    const quasis = node.quasis || [];
                    const expressions = node.expressions || [];
                    for (let index = 0; index < quasis.length; index += 1) {
                        const quasi = quasis[index];
                        parts.push({
                            type: 'static',
                            value: (quasi.value && (quasi.value.cooked ?? quasi.value.raw)) || '',
                        });
                        if (index < expressions.length) parts.push({ type: 'dynamic', node: expressions[index] });
                    }
                    return;
                }
                const constant = staticString(node);
                if (constant !== null) {
                    parts.push({ type: 'static', value: constant });
                    return;
                }
                parts.push({ type: 'dynamic', node });
            }

            function reportIfUnsafe(node, parts) {
                const staticText = parts.filter((part) => part.type === 'static').map((part) => part.value).join('');
                const markerPattern = isFetchXml ? FETCHXML_MARKERS : ODATA_MARKERS;
                if (!markerPattern.test(staticText)) return;
                const dynamicParts = parts.filter((part) => part.type === 'dynamic');
                if (dynamicParts.length === 0) return;
                if (dynamicParts.every((part) => isSafeValue(part.node))) return;
                context.report({
                    node,
                    messageId: isFetchXml ? 'unsafeFetchXml' : 'unsafeOData',
                });
            }

            return {
                TemplateLiteral(node) {
                    if (!node.expressions || node.expressions.length === 0) return;
                    if (node.parent && node.parent.type === 'BinaryExpression' && node.parent.operator === '+') return;
                    const parts = [];
                    collectParts(node, parts);
                    reportIfUnsafe(node, parts);
                },
                BinaryExpression(node) {
                    if (node.operator !== '+') return;
                    if (node.parent && node.parent.type === 'BinaryExpression' && node.parent.operator === '+') return;
                    const parts = [];
                    collectParts(node, parts);
                    reportIfUnsafe(node, parts);
                },
                CallExpression(node) {
                    if (!node.callee || node.callee.type !== 'MemberExpression') return;
                    if (node.callee.computed || !node.callee.property || node.callee.property.type !== 'Identifier') return;
                    if (node.callee.property.name !== 'concat') return;
                    const parent = node.parent;
                    if (
                        parent &&
                        parent.type === 'MemberExpression' &&
                        parent.object === node &&
                        !parent.computed &&
                        parent.property &&
                        parent.property.type === 'Identifier' &&
                        parent.property.name === 'concat' &&
                        parent.parent &&
                        parent.parent.type === 'CallExpression' &&
                        parent.parent.callee === parent
                    ) {
                        return;
                    }
                    const parts = [];
                    collectParts(node.callee.object, parts);
                    for (const argument of node.arguments || []) collectParts(argument, parts);
                    reportIfUnsafe(node, parts);
                },
            };
        },
    };
}

const plugin = {
    meta: {
        name: '@alm4dataverse/eslint-plugin',
        version: '1.0.0',
    },
    rules: {
        'no-unsafe-fetchxml': createRule('fetchxml'),
        'no-unsafe-odata-query': createRule('odata'),
    },
};

export default plugin;
export { createRule };
