import js from '@eslint/js'
import globals from 'globals'
import powerApps from '@microsoft/eslint-plugin-power-apps'
import reactHooks from 'eslint-plugin-react-hooks'
import tseslint from 'typescript-eslint'
import alm4dataverse from './eslint-plugin-alm4dataverse.mjs'

const reactHookRules =
    reactHooks.configs?.['recommended-latest']?.rules ??
    reactHooks.configs?.flat?.recommended?.rules ??
    reactHooks.configs?.recommended?.rules ??
    {}

/**
 * Recommended baseline for Power Platform JavaScript, TypeScript and React projects.
 *
 * Projects import this preset from their own eslint.config.mjs and add their
 * overrides after the spread. ALM4Dataverse BUILD checks that each package.json
 * project references this repository-owned copy of the preset and that the copy
 * still matches the shipped defaults.
 */
export default [
    {
        ignores: [
            '**/node_modules/**',
            '**/dist/**',
            '**/build/**',
            '**/out/**',
            '**/bin/**',
            '**/obj/**',
            '**/generated/**',
            '**/*.min.js',
        ],
    },
    js.configs.recommended,
    ...tseslint.configs.recommended,
    {
        files: ['**/*.{js,mjs,cjs,jsx,ts,tsx}'],
        languageOptions: {
            parser: tseslint.parser,
            ecmaVersion: 'latest',
            sourceType: 'module',
            parserOptions: {
                ecmaFeatures: { jsx: true },
            },
            globals: {
                ...globals.browser,
                ...globals.es2022,
                ComponentFramework: 'readonly',
                Xrm: 'readonly',
            },
        },
        plugins: {
            '@microsoft/power-apps': powerApps,
            '@alm4dataverse': alm4dataverse,
            'react-hooks': reactHooks,
        },
        settings: {
            ...(powerApps.configs.paCheckerHosted.settings || {}),
        },
        rules: {
            ...(powerApps.configs.paCheckerHosted.rules || {}),
            ...reactHookRules,
            '@alm4dataverse/no-unsafe-fetchxml': 'error',
            '@alm4dataverse/no-unsafe-odata-query': 'error',
            'no-eval': 'error',
            'no-with': 'error',
        },
    },
]
