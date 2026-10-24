# Attachments

Image attachments on the inbound webhook must become Cursor `prompt.images`. Non-images are skipped. More than five images must be handled (cap or reject), not silently dropped at create time.

## Sub-features

- `attach-parse` stores `url` + `content_type` on the inbound message (works).
- `attach-images` puts images on `POST /v1/agents` `prompt.images` (broken).
- `attach-skip-non-image` ignores non-image types at create time.
- `attach-over-five` caps or errors past five images.

## How to get to it (user POV)

- Send an iMessage with a screenshot. The agent should see the image.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Parsed, then dropped (exposes T-42).** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_media --chat chat_media --text "see screenshot" --attachment-url https://cdn.example/a.png --attachment-type image/png --evidence /tmp/luminite-verify/evidence/$RUN_ID/attachments-inbound`. HTTP `202`. `last-inbound` `media` is `[{"url":"https://cdn.example/a.png","content_type":"image/png"}]`.
- **Create body has no images.** Run `.cursor/skills/verify-luminite/scripts/drive.sh cursor-start --text "see screenshot" --evidence /tmp/luminite-verify/evidence/$RUN_ID/attachments-create`. `last_req.json.prompt` is `%{text: ...}` only. Orchestrator `start_agent` opts are `prompt: message.text` — media is never passed.
- **Missing url still 202.** Payload `attachments: [{}]` 202s with empty media.
- **Live images.** Needs `CURSOR_API_KEY` to prove Cursor accepted `prompt.images`. Closest offline drive is `cursor-start` showing they are absent.
- **Proof.** last-inbound has the URL; create body does not. Do not treat parse-only as "images reached Cursor".

## Gotchas

- T-42: image attachments are parsed then dropped.
- Fake `start_agent` stores `prompt` as the text keyword only.
- `content_type` may be null. Assert the URL first.
