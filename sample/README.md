# Test data & scenarios

The worker reads each blob as **UTF-8 text** (no PDF parsing — that was a
deliberate choice so the demo stays about messaging, not document extraction).
So the test documents here are plain `.txt` files. See the note on PDFs at the
bottom.

There are two ways to feed the worker:

- **A. Upload a file** to the `documents` blob container → Event Grid → Function
  → Service Bus → worker. Exercises the whole pipeline.
- **B. Send a message by hand** from **Service Bus Explorer → Send Mode**.
  Skips Blob/Event Grid/Function and drops a message straight on the queue.
  Bodies live in [`messages/`](messages).

## A. Upload these files (happy path + edge cases)

| File | Scenario | Expected result |
|---|---|---|
| `sample.txt` | Normal short document | Summarised; `results/<id>.json` written; message **Completed** |
| `invoice.txt` | Structured document (tables/numbers) | Summarised; Completed |
| `empty.txt` | Empty file → no text | `text` mode returns the "(binary document; placeholder)" summary; Completed |
| `long-document.txt` | ~25 KB file | Text truncated to 4000 chars before summarising; Completed |
| `fail.txt` | **Filename contains `fail`** | Worker throws → **Abandon** → redelivered up to `MaxDeliveryCount` (5) → **Dead-letter queue**. (Content is never read.) |

## B. Send these bodies from Service Bus Explorer (Send Mode)

| File | Scenario | Expected result |
|---|---|---|
| [`messages/fail.json`](messages/fail.json) | `documentId: "fail"` | Worker throws **before** touching storage → Abandon → redelivery → **DLQ**. No blob needed. |
| [`messages/invalid-missing-fields.json`](messages/invalid-missing-fields.json) | No `documentId` | **Dead-lettered immediately** (`DeadLetterMessageAsync`, reason `InvalidMessage`). No retries. |
| [`messages/malformed.txt`](messages/malformed.txt) | Body is not valid JSON | Deserialization throws → caught → Abandon → redelivery → **DLQ**. |
| [`messages/valid-template.json`](messages/valid-template.json) | Well-formed request | Replace `<STORAGE_ACCOUNT>` and make sure the blob exists first; then it's Completed like an uploaded file. |

### Watching it

- **Queue Overview** shows Active / Dead-letter counts.
- Service Bus Explorer → **Peek Mode** → *Peek from start*: after a failed
  attempt the message is still there (Peek-Lock, not delete-on-receive).
- Successful runs write `Worker/results/<documentId>.json` (or wherever
  `RESULTS_DIR` points).

## What about a real PDF?

You *can* upload a `.pdf` — the Blob → Event Grid → Function → Service Bus part
works fine and it's a nice "a PDF kicked this off" moment. But because the
worker decodes the blob as UTF-8, the extracted "text" will be binary garbage,
so the summary won't be meaningful. If you want a clean summary, use a `.txt`
file (or paste the same content into `valid-template.json`). Adding real PDF
extraction was explicitly out of scope for this demo.
