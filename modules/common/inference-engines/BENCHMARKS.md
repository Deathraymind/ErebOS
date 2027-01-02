# Inference benchmarks

Desktop: RX 9060 XT 16 GB (PCIe 5.0 x16), RX 6700 XT 12 GB (PCIe 3.0 x4), 32 GB DDR4-2666.

## Parallel requests

Qwen3.5-4B Q4_K_M, Ocak on the RX 6700 XT, port 8091. Measured 2027-01-02.

| Requests at once | Combined tok/s | Each tok/s | Gain |
|---:|---:|---:|---:|
| 1 | 78 | 78 | 1.0x |
| 2 | 118 | 59 | 1.5x |
| 4 | 185 | 46 | 2.4x |
| 8 | 243 | 30 | 3.1x |

- 400 tokens per request, short prompt. Two runs agreed within about 2%.
- Mostly measures writing. Reading long prompts is not covered.
- Ocak batches up to 8 requests, and only for the same model.
- Starting point for research agents: 4.

Rerun with `bash bench-parallel.sh`. Close opencode first. The run is valid
only if the token counts are 400, 800, 1600 and 3200.

## Single requests

Ocak 0.22.0, before 2027-01-02. The Qwen4 runs used a 162-token prompt and
easy text, so they are optimistic.

| Model | Card | Reading tok/s | Writing tok/s |
|---|---|---:|---:|
| Qwen4 35B IQ4_XS | 9060 XT | 299-316 | 83-91 |
| Qwen4 35B IQ4_XS | 6700 XT | 39 | 37 |
| Qwen4 35B IQ4_XS | both | 852 | 66 |
| Gemma 4 12B | 9060 XT | 857-897 | 36-40 |
| Gemma 4 12B | 6700 XT | 783 | 36-37 |
