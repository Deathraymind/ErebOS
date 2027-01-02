URL=http://127.0.0.1:8091
BODY='{"model":"Qwen3.5-4B-Q4_K_M","max_tokens":400,"messages":[{"role":"user","content":"Write a very long, detailed story about a lighthouse keeper."}]}'
req() { curl -s $URL/v1/chat/completions -H 'Content-Type: application/json' -d "$BODY" > /dev/null; }
count() { curl -s $URL/metrics | awk '/^ocak_tokens_generated_total/ {print $2}'; }

req   # warm up
for n in 1 2 4 8; do
  c0=$(count); t0=$(date +%s.%N)
  for i in $(seq $n); do req & done; wait
  t1=$(date +%s.%N); c1=$(count)
  awk -v n=$n -v a=$c0 -v b=$c1 -v s=$t0 -v e=$t1 \
    'BEGIN {r=(b-a)/(e-s); printf "%d at once: %5d tok in %5.1f s = %6.1f tok/s total, %5.1f each\n", n, b-a, e-s, r, r/n}'
done
