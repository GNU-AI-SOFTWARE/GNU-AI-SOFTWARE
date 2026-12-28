# PQC review — crypto/math code (pqc-team)

**Date**: 2026-12-20
**Scope**: `/home/claire/GNU-AI/neuron-translator/src/llm.c` + any file in `/home/claire/GNU-AI/*/src/` containing `sha256`, `crypto`, `random`, `constant-time`.
**Categories searched**: non-constant-time comparison of secrets, weak PRNG, truncated hashing, unbounded buffers.
**Files examined**: `neuron-translator/src/{llm.c,sha256.c,neuron.c,commands.c,llm-cmd.c}`, `data-base-translator/src/{sha256.c,curate.c,contract.c,storage*.c}`, `orchestrator-translator/src/{sha256.c,orchestrate.c,agent.c,...}`, `inference-translator/src/training.c` (`inf_sha256_hex`) and all `*.c` files of the repositories for the patterns `memcmp`/`strcmp` on digests, `rand`/`srand`/`time(NULL)`, unbounded `strcpy`/`sprintf`.

---

## Findings

### F1 — Weak PRNG (xorshift32) for sampling — severity: **low**
- **File:line**: `neuron-translator/src/llm.c:227-235` (function `prng_float`), used at `llm.c:1173` (`sample_token`) and via `llm_sample_row0` / `llm_generate_ex` (`llm.c:1146`, `llm.c:1188`).
- **Explanation**: `prng_float` is a xorshift32 (`x^=x<<13; x^=x>>17; x^=x<<5`), a non-cryptographic 32-bit-state PRNG, with fallback `x ? x : 1u`. The seed comes from the user (default `1`). In the current state of the code, this PRNG is **not** used to derive secrets (no key, nonce, IV, session token): it only feeds the token sampling distribution. The risk is therefore latent: any future reuse of this PRNG for a security identifier would be immediately breakable (2³² state space, predictable).
- **Fix**: isolate `prng_float` behind a clearly named `llm_rng_*` interface documented « non cryptographique — ne jamais utiliser pour un secret »; if a security randomness need arises (e.g. run id, nonce), use `getrandom(2)` / `/dev/urandom`.

### F2 — Large stack buffer in the incremental pass — severity: **low**
- **File:line**: `neuron-translator/src/llm.c:841` — `float attrow[LLM_MAX_SEQ];` avec `LLM_MAX_SEQ = 4096` (`include/llm.h:55`), soit **16 Ko sur la pile** par appel de `llm_forward_step_x`.
- **Explanation**: the array is bounded (index `s <= pos < LLM_MAX_SEQ`, `llm.c:843-852`), so no overflow, but 16 KiB of stack per call is significant for an embedded Hurd *translator* (stack often limited to a few tens of KiB per thread). Deep recursion or nested calls could cause stack exhaustion.
- **Fix**: move `attrow` into the model's scratch area (already heap-allocated, e.g. after `OFF_DLOGITS`) or allocate it on the heap at first use; failing that, document the function's stack footprint.

### F3 — ~56 KiB of stack arrays in `sample_token` — severity: **low**
- **File:line**: `neuron-translator/src/llm.c:1101` (`float scaled[LLM_VOCAB]`, 32 Ko), `llm.c:1125` (`bool keep[LLM_VOCAB]`, 8 Ko), `llm.c:1148` (`uint16_t order[LLM_VOCAB]`, 16 Ko), avec `LLM_VOCAB = 8192` (`include/llm.h:46`).
- **Explanation**: correct bounds (`nvoc` capped at `LLM_VOCAB`, `llm.c:1104-1106`), but the cumulative stack footprint (~56 KiB) + that of `llm_generate_ex` (F4) makes the call chain vulnerable to stack exhaustion on small embedded stacks.
- **Fix**: reuse a single model scratch area for `scaled`/`keep`/`order`, or allocate these arrays on the heap (they are only used during sampling).

### F4 — 8 KiB stack buffer in `llm_generate_ex` — severity: **low**
- **File:line**: `neuron-translator/src/llm.c:1196` — `uint16_t ctx[LLM_MAX_SEQ];` (8 KiB); the `char tok[64]` buffer (`llm.c:1217`) is correctly bounded by `llm_decode(..., sizeof tok)`.
- **Explanation**: `n` is capped at `LLM_MAX_SEQ` (`llm.c:1198`, `llm.c:1209-1210`), so no overflow; same stack-footprint remark as F2/F3.
- **Fix**: idem F2 — heap scratch area or reusable static buffer.

### F5 — Deterministic weight initialization via multiplicative PRNG — severity: **info**
- **File:line**: `neuron-translator/src/llm.c:280-282` (`seed = i * 2654435761U`), idem `neuron-translator/src/neuron.c:310-312`, `neuron-translator/src/commands.c:315-318`.
- **Explanation**: the weights are filled by a deterministic sequence (Knuth multiplicative constant, 23-bit mask). This is not cryptography (no secret), but a loaded then re-initialized model will produce identical weights — intended behavior for reproducibility, to be documented as such. No security impact.
- **Fix**: none required; add a comment « déterministe par conception (reproductibilité) — ne pas utiliser pour du matériel de clé ».

---

## Compliant points (verified, no finding)

- **Constant-time comparison of the SHA-256 seal**: `neuron-translator/src/llm.c:433-436` — digest comparison via `volatile uint8_t seal_diff |= digest[i] ^ buf[...]` over the full 32 bytes, without early-exit. ✅ compliant.
- **No truncated hashing**: all SHA-256 digests are used in full (32 bytes / 64 hex) — `sha256.c` (neuron), `dbt_sha256_hex` (data-base, `char out[65]`), `orc_sha256_hex` (orchestrator), `inf_sha256_hex` (inference, `char out[65]`). The `memcmp` in `data-base-translator/src/curate.c:382,401` compare 65-byte dedup keys (full hex hash), not secrets. ✅
- **FIPS 180-4-compliant SHA-256 implementations**: the three variants (`neuron`, `data-base`, `orchestrator`) share the same K/H0 constants and a correct padding (0x80 + zeros + 64-bit big-endian length); `inf_sha256_hex` (`inference-translator/src/training.c:39-100`) likewise (padding `((len+8)/64+1)*64`, big-endian length). ✅
- **Bounded file loading**: `llm_load_verified` (`llm.c:391-460`) limits the size to `LLM_FILE_MAX_BYTES` (64 MiB), validates `fsz == off + payload + trailer`, bounds `n_merges <= LLM_BPE_MAX_MERGES`, and checks ids `< LLM_VOCAB` before indexing. ✅
- **Bounded tokenization buffers**: `llm_tokenize` (`llm.c:497-505`), `llm_encode` (`llm.c:599-621`), `llm_decode`/`bpe_expand` (`llm.c:605-645`) check `w < outsz` / `w + 1 < outsz` on every write. ✅
- **No hardcoded secret** (API key, password) found in the repositories; `time(NULL)` is only used for the `train_at` metadata, never as a secret seed.

---

## Summary

| # | File:line | Category | Severity |
|---|---------------|-----------|---------|
| F1 | neuron-translator/src/llm.c:227 | Weak PRNG (xorshift32, non-secret use) | low |
| F2 | neuron-translator/src/llm.c:841 | Stack buffer 16 KiB (attrow) | low |
| F3 | neuron-translator/src/llm.c:1101 | Stack buffers ~56 KiB (sample_token) | low |
| F4 | neuron-translator/src/llm.c:1196 | Stack buffer 8 KiB (ctx) | low |
| F5 | neuron-translator/src/llm.c:280 | Deterministic weight init (info) | info |

**No non-constant-time comparison of a secret, no truncated hash, no truly unbounded buffer detected.** The findings are low/info severity: weak PRNG confined to a non-cryptographic use and high but bounded stack footprint in the LLM translator.
