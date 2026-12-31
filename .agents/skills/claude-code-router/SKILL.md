---
name: claude-code-router
description: >-
  Architectural pattern for a local multi-model routing control plane: model
  selection, fallback routing, progressive tool disclosure, and request
  observability across coding agents. Use when designing model routing rules
  or lightweight local agent gateways without installing external proxies.
---

# Claude Code Router (Pattern Reference)

Reference pattern from `musistudio/claude-code-router` for routing coding-agent requests across providers and models from a single local control plane.

## Core Principles

1. **Unified Routing & Fallback:** Route tasks by capability or cost tier (default, background/lightweight, reasoning, long-context) with ordered fallback models and retries.
2. **Progressive Tool Disclosure:** Expose only compact tool summaries first and load detailed schemas on demand to keep prompt context lean.
3. **Observability:** Track resolved route, latency, token usage, and failure reasons for every call.
4. **Workspace Scope Note:** Do not install external npm/Node proxies or cloud dependencies into offline Flutter workspaces like `3DTARA`.
