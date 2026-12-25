# Software Requirements Specification: `vanta-vault`
**Component:** Scoped Local Memory & Context Engine  
**Ecosystem:** Vanta Suite (`vanta-prime`, `vanta-desk`, `vanta-suite`)  
**Status:** Draft / Proposal  

---

## 1. Overview & Purpose
`vanta-vault` provides persistent, local-first memory and semantic retrieval for `vanta-prime`. Unlike standard RAG pipelines that expose all indexed data to an agent, `vanta-vault` enforces **capability-scoped memory namespaces**, ensuring that an agent task can only read or write to explicitly authorized memory domains.

### 1.1 Goals
- Eliminate "cold starts" by giving `vanta-prime` episodic memory (past actions, outcomes, and user corrections).
- Provide fast, offline semantic and keyword search over local files, notes, and structured user preferences.
- Enforce strict deny-by-default access control at the namespace and document level.

---

## 2. Integration with Vanta Suite
- **Composition (`vanta-suite`):** Registered as a standard Vanta memory/context provider addon.
- **Control Plane (`vanta-prime`):** Exposes tools (`vault.query`, `vault.store`, `vault.forget`, `vault.list_namespaces`) gated by `vanta-prime`'s capability policy.
- **Desktop Context (`vanta-desk`):** Optional read-only ingestion of approved workspace directories or clipboard history when explicitly enabled.

---

## 3. Functional Requirements

### 3.1 Memory Types
- **FR-01 (Episodic Memory):** Store structured summaries of completed agent tasks, including goal, tools used, outcome (success/failure), and user feedback.
- **FR-02 (Semantic Knowledge Base):** Index local Markdown, plain text, PDF, and code files into chunked embeddings for hybrid (vector + BM25) retrieval.
- **FR-03 (Structured Preferences):** Key-value store for deterministic user facts and preferences (e.g., preferred editor, coding conventions, timezone).

### 3.2 Namespace & Scoping
- **FR-04 (Isolated Namespaces):** All memory entries must belong to a named namespace (e.g., `work/project-a`, `personal/notes`, `system/episodes`).
- **FR-05 (Scoped Queries):** Every query from `vanta-prime` must include a capability token specifying allowed namespaces and access modes (`read`, `write`, `delete`).
- **FR-06 (Zero-Leakage Filtering):** Vector and keyword search must filter by authorized namespaces *before* scoring and returning results (pre-filtering, never post-filtering).

### 3.3 Lifecycle & Maintenance
- **FR-07 (TTL & Decay):** Support optional time-to-live (TTL) policies for ephemeral memories (e.g., auto-expire session scratchpads after 7 days).
- **FR-08 (Incremental Re-indexing):** Watch designated local directories and incrementally update embeddings only when file hashes change.
- **FR-09 (Human Inspection & Editing):** Provide a CLI (`vanta-vault inspect`, `vanta-vault forget`) allowing the user to view, export, or permanently delete any stored memory.

---

## 4. Security & Capability Model
- **Deny-by-Default:** No namespace is accessible unless explicitly granted in the active task's capability manifest.
- **Encryption at Rest:** Optional SQLCipher / LUKS-compatible encrypted storage for sensitive namespaces.
- **No External Telemetry:** All embedding generation must run locally (e.g., via ONNX Runtime, llama.cpp, or Ollama) with zero outbound network calls.

---

## 5. Non-Functional Requirements
- **NFR-01 (Latency):** Hybrid search queries over 50,000 chunks must return top-$k$ results in under 150ms on standard desktop hardware.
- **NFR-02 (Storage):** Single-file embedded database (e.g., SQLite with `sqlite-vec` and FTS5) to simplify backups and portability.
- **NFR-03 (Footprint):** Idle memory usage under 50MB when no embedding model is actively loaded; unload embedding models after configurable idle timeout.

---

## 6. Proposed Interface (Tool Schema)
```json
{
  "tool": "vault.query",
  "parameters": {
    "query": "string",
    "namespaces": ["string"],
    "top_k": 5,
    "memory_types": ["episodic", "semantic", "preference"]
  }
}
```

---

## 7. Phased Roadmap
1. **MVP:** SQLite + FTS5 + `sqlite-vec`, local ONNX embeddings, manual CLI ingestion, and namespace-scoped `vault.query` / `vault.store`.
2. **v1.0:** Automatic episodic summarization hook for `vanta-prime`, directory watcher for incremental indexing, and TTL expiration.
3. **Future:** Knowledge graph extraction for entity relationships and encrypted namespace vaults.