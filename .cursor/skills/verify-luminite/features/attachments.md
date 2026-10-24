# Inbound attachments

A provider can include Linq-class `attachments` on the inbound webhook. Valid entries (`url`, optional `content_type`) are accepted with the message. Missing required fields still fail independently of attachments.

## Sub-features

- `attach-accept` returns 202 for a valid payload that includes an attachment URL.
- `attach-normalize` stores `url` and `content_type` on the inbound message media.
- `attach-optional` still 202s when `attachments` is omitted or an empty list.

## How to get to it (user POV)

- Send an iMessage with an image or file. The provider includes `attachments: [{url, content_type}]` on the webhook POST.
- Send a text-only iMessage (`attachments` omitted or `[]`).

## Driving it with verify-luminite

Preconditions:

- Luminite is healthy at `http://127.0.0.1:4173`.
- `doctor.sh` reports `secret_configured=true`.
- `drive.sh reset` has been run.

- **Post with media.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_media --chat chat_media --text "see screenshot" --attachment-url https://cdn.example/a.png --attachment-type image/png --evidence /tmp/luminite-verify/evidence/$RUN_ID/attachments-action`. HTTP status is `202`. Body `id` is `msg_media`.
- **Read normalized media.** Run `.cursor/skills/verify-luminite/scripts/drive.sh last-inbound --evidence /tmp/luminite-verify/evidence/$RUN_ID/attachments-state`. `media` is `[{"url":"https://cdn.example/a.png","content_type":"image/png"}]`.
- **Text-only still works.** Run `.cursor/skills/verify-luminite/scripts/drive.sh reset` then `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_text --chat chat_text --text "no file" --evidence /tmp/luminite-verify/evidence/$RUN_ID/attachments-text`. HTTP status is `202`. `last-inbound` has `media` `[]`.
- **Proof.** The 202 body plus `last-inbound` media. The 202 response does not echo attachments; inspect last-inbound for the stored media.

## Gotchas

- Attachment objects without a `url` are dropped, not 422. A payload of `attachments: [{}]` still 202s with empty media.
- Orchestrator sends only `message.text` to Cursor. Media is stored on the inbound message and is not forwarded to the Fake/HTTP cursor. Do not assert that the agent prompt contains the URL.
- `content_type` may be null when the provider omits it. Assert the URL first.
