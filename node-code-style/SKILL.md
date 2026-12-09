---
name: node-code-style
description: Production Node.js / TypeScript code style, linting, and formatting standards based on the industry-standard ESLint (~25K⭐) + Prettier (~50K⭐) + typescript-eslint stack. Use when writing or reviewing Node/TS code, configuring ESLint/Prettier, setting up a new TS project, establishing team conventions, or refactoring an existing Node codebase for consistency.
---

# Node.js / TypeScript Production Code Style

Consistent style and automated enforcement keep Node/TS codebases maintainable across teams and time. This skill is grounded in the industry-standard tooling stack: **ESLint** (~25K⭐) for linting, **Prettier** (~50K⭐) for formatting, and **typescript-eslint** for TypeScript-specific rules. Configure once, enforce automatically in CI and pre-commit.

## When to Use This Skill

- Creating a new Node.js / TypeScript project (ESM or CJS)
- Setting up ESLint + Prettier + typescript-eslint toolchain
- Writing or reviewing Node/TS source for style consistency
- Establishing team coding conventions
- Refactoring an existing Node codebase to a single style

## Baseline Tooling

| Tool | Role | Notes |
|---|---|---|
| **ESLint 9+** (flat config `eslint.config.mjs`) | Linter | Static analysis, catches bugs + enforces conventions |
| **Prettier** | Formatter | Owns all formatting (indent, quotes, spacing, line width) |
| **typescript-eslint** | TS rules | Parser + plugin, `recommended` + `recommendedTypeChecked` |
| **eslint-config-prettier** | Conflict resolver | Disables ESLint style rules that conflict with Prettier |
| **TypeScript** (`strict: true`) | Type checker | `tsc --noEmit` in CI; strict mode is the default |

Let **Prettier own formatting** and **ESLint own logic/conventions**. Never fight between them — `eslint-config-prettier` turns off the overlap.

## Quick Start (copy-paste configs)

### `eslint.config.mjs` (flat config, ESLint 9)

```js
import js from "@eslint/js";
import tseslint from "typescript-eslint";
import prettierConfig from "eslint-config-prettier";

export default tseslint.config(
  { ignores: ["dist/**", "node_modules/**", "output/**"] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  prettierConfig,
  {
    rules: {
      "@typescript-eslint/no-unused-vars": ["error", { argsIgnorePattern: "^_", varsIgnorePattern: "^_" }],
      "@typescript-eslint/consistent-type-imports": ["error", { prefer: "type-imports" }],
      "no-console": "off",
      "no-unused-private-class-members": "error",
    },
  },
);
```

### `.prettierrc`

```json
{
  "printWidth": 100,
  "tabWidth": 2,
  "semi": true,
  "singleQuote": false,
  "trailingComma": "all",
  "arrowParens": "always",
  "endOfLine": "lf"
}
```

### `package.json` scripts

```json
{
  "scripts": {
    "lint": "eslint .",
    "lint:fix": "eslint . --fix",
    "format": "prettier --write .",
    "format:check": "prettier --check .",
    "typecheck": "tsc --noEmit"
  }
}
```

### `tsconfig.json` essentials

```jsonc
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "NodeNext",
    "moduleResolution": "NodeNext",
    "lib": ["ES2022"],
    "strict": true,
    "noEmit": true,
    "skipLibCheck": true,
    "esModuleInterop": true,
    "resolveJsonModule": true,
    "allowImportingTsExtensions": true   // when running via tsx/node-native TS
  }
}
```

## Fundamental Patterns

### Pattern 1: ESM-first

Use `"type": "module"` in `package.json`. Import Node builtins with the `node:` prefix. Include the file extension in relative imports (`.ts` under tsx/Node-native TS, `.js` in compiled output).

```ts
import { readFileSync } from "node:fs";
import { Agent } from "@earendil-works/pi-agent-core";   // external, no extension
import { buildModel } from "./llm.ts";                    // relative, with extension
```

### Pattern 2: Formatting belongs to Prettier

Do not hand-align, do not argue about quotes or semicolons. Commit `.prettierrc` and run `pnpm format`. Prettier defaults: **2-space indent, double quotes, semicolons, trailing commas everywhere, 100-char width**.

### Pattern 3: Types are strict, no `any`

`strict: true` in tsconfig. Prefer `unknown` over `any` for values of unknown shape, then narrow. Add explicit return types to public/exported functions.

```ts
export function parseArticle(raw: unknown): Article {
  if (typeof raw !== "string") throw new TypeError("article must be a string");
  return { markdown: raw, length: raw.length };
}
```

### Pattern 4: async/await, never raw `.then` chains

Use `async`/`await` for all asynchronous work. Every `await` lives in a `try/catch` or is surfaced to the caller. Handle errors explicitly — no swallowed rejections.

```ts
async function runWriter(brief: string): Promise<string> {
  try {
    const resp = await writer.prompt(brief);
    return resp.lastAssistantText;
  } catch (err) {
    throw new Error(`writer failed for brief "${brief.slice(0, 40)}": ${(err as Error).message}`, { cause: err });
  }
}
```

### Pattern 5: Error handling with context

Throw `Error` (or subclasses) with a descriptive message and `cause`. Catch at the boundary (entry point / tool executor), log, and exit with a non-zero code. Tools that fail throw — the agent loop surfaces `isError` to the LLM.

### Pattern 6: Consistent naming

- **Files**: `kebab-case.ts` (`agent-loop.ts`, `format-skill.ts`)
- **Variables / functions**: `camelCase`
- **Types / Classes / Enums**: `PascalCase`
- **Constants**: `UPPER_SNAKE_CASE` (`MAX_RETRIES`, `DEFAULT_TOPIC`)
- **Booleans**: prefix with `is/has/can/should` (`isValid`, `hasSections`)

### Pattern 7: Import ordering

Group and order: (1) Node builtins (`node:`), (2) external packages, (3) internal (`./` / `../`). Separate groups with a blank line. `eslint-plugin-import` or simple convention enforces this.

```ts
import { readFile } from "node:fs/promises";
import { Agent } from "@earendil-works/pi-agent-core";

import { buildModel } from "./llm.ts";
import { MAX_RETRIES } from "./config.ts";
```

### Pattern 8: Type-only imports

Use `import type` for types to keep runtime imports clean (enforced by `@typescript-eslint/consistent-type-imports`).

```ts
import type { AgentTool } from "@earendil-works/pi-agent-core";
import { Type } from "typebox";
```

### Pattern 9: Project layout

```
src/
  index.ts            entry point
  config.ts           constants
  <area>/
    *.ts              kebab-case files
test/ or *.test.ts    colocated or separate
```

Keep entry points thin; push logic into small, named modules.

### Pattern 10: Reproducible deps

Pin a package manager (`"packageManager": "pnpm@x.y.z"`). Commit the lockfile. `engines.node` declares the minimum runtime.

## Reviewing Code With This Skill

When reviewing, check:

1. `pnpm lint` and `pnpm typecheck` pass clean.
2. `pnpm format:check` passes (no unformatted files).
3. No `any` without justification; public functions have return types.
4. Errors carry context (`cause` + descriptive message); none swallowed.
5. Naming follows the conventions above; files are kebab-case.
6. Imports are ordered and type-only where appropriate.

## Common Anti-Patterns to Refactor Away

- Mixing CJS `require` into an ESM project
- Hand-formatted code that disagrees with Prettier
- `any` casts that bypass the type checker
- `.then().catch()` chains where `async/await` reads more clearly
- Catch blocks that swallow errors silently (`catch {}`)
- Inconsistent file naming (mixing `camelCase.ts` and `kebab-case.ts`)
- Relative imports missing extensions under NodeNext resolution

## Tooling Versions (target the latest major)

- ESLint 9 (flat config)
- Prettier 3
- typescript-eslint 8
- TypeScript 5.7+
- Node 22 LTS or newer

Install in one go:

```bash
pnpm add -D eslint @eslint/js typescript-eslint eslint-config-prettier prettier globals
```
