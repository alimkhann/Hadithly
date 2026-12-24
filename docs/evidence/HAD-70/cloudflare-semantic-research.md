# HAD-70 · EmbeddingGemma 2 on Cloudflare

Reviewed 2026-12-24. Cloudflare [announced availability on November 12](https://developers.cloudflare.com/changelog/post/2026-11-12-embeddinggemma-2-workers-ai/).
This review used public documentation only. Account access, remaining quota,
retrieval quality and live responses remain unverified.

## Search contract

The [Workers AI model card](https://developers.cloudflare.com/workers-ai/models/embeddinggemma-2/)
specifies `@cf/google/embeddinggemma-2`. Set `dimensions` to **256** for
both passages and searches. The default is 768. Each input has an 8,192-token
budget including its prefix. Use the documented retrieval formats.

| Input | Format |
| --- | --- |
| Passage | `title: {title} \| text: {passage}` |
| Untitled passage | `title: none \| text: {passage}` |
| Search | `task: search result \| query: {query}` |

Pass an array of formatted strings as `input` to `env.AI.run(model, { input, dimensions: 256 })`.
The model returns `data[i].embedding` in input order and token counts in
`usage`. Check that every input has exactly one matching index and 256
finite floats. The [REST API](https://developers.cloudflare.com/workers-ai/get-started/rest-api/)
uses a server-side bearer token and
`POST /client/v4/accounts/{account_id}/ai/run/@cf/google/embeddinggemma-2`
on `api.cloudflare.com`. Check `success` before reading the model output in `result`.

For a trial, use a 256-dimensional [cosine index](https://developers.cloudflare.com/vectorize/reference/what-is-a-vector-database/).
[Upsert](https://developers.cloudflare.com/vectorize/reference/client-api/) passage
vectors under stable IDs and confirm visibility before testing because indexing
is asynchronous. [Query](https://developers.cloudflare.com/vectorize/best-practices/query-vectors/)
with the search vector alone. Resolve returned IDs against authorized editions
before displaying results.

## Free capacity

- [Workers AI](https://developers.cloudflare.com/workers-ai/platform/pricing/)
  includes 10,000 neurons daily, resetting at 00:00 UTC. EmbeddingGemma 2 uses
  154 neurons per million input tokens, about 64.9 million tokens per day if
  used alone. Free requests fail after exhaustion. Paid overages are billable.
- [Vectorize Free](https://developers.cloudflare.com/vectorize/platform/pricing/)
  includes 5 million stored dimensions and 30 million queried dimensions per
  month. For one active index with `N` stored vectors and `Q` monthly queries,
  budget `256 × N` stored and `256 × (N + Q)` queried. With no other usage,
  **19,531 vectors** leave room for **97,656 queries**. Count each chunk,
  language and overlapping index version separately.
- [Vectorize limits](https://developers.cloudflare.com/vectorize/platform/limits/)
  cap IDs at 64 bytes and upserts at 1,000 vectors per Worker batch or 5,000
  over HTTP. Request at most 100 matches with IDs and scores alone or 50
  with values or full metadata. [Workers AI limits](https://developers.cloudflare.com/workers-ai/platform/limits/)
  list 3,000 requests per minute for text embeddings. The model card classifies
  this model as multimodal and gives no specific throughput guarantee.

## Query privacy

[Workers AI](https://developers.cloudflare.com/workers-ai/platform/data-usage/)
processes the query text. Standard stateless inference discards content after
serving the request, subject to legal exceptions. Cloudflare excludes customer
content from training and may retain operational metadata. This commitment
does not establish a retention period for Vectorize query vectors.

Keep searches in POST bodies. [Workers invocation logs](https://developers.cloudflare.com/workers/observability/logs/workers-logs/)
can include URLs and query strings. Prefer direct inference because
[AI Gateway logging](https://developers.cloudflare.com/ai-gateway/observability/logging/)
defaults to enabled. Keep queries and their embeddings out of logs, traces,
caches and upserts. Store only passage vectors and IDs. Verify actual logging
settings and Vectorize query handling before using private searches.
