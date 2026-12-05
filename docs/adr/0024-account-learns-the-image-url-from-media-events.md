# 0024. Account learns the image URL from media events

- Status: Accepted
- Date: 2026-12-05

## Context

A user links an avatar or a banner by `PUT /users/me/avatar {assetId}` (README 4.2). Account verifies the asset with media-service first, and stores the asset id and the URL of the largest variant. While media still processes the picture the asset is `PROCESSING` and has no variants, so the link is made and `avatar_url` stays `NULL` ([`V2__image_urls.sql`](../../contracts/db-schema/postgres/account/V2__image_urls.sql)). Nothing in the first design fills the URL in afterwards: the user would have to repeat the `PUT` once the picture is ready, and the `profile-updated` event that catalog uses for its author snapshot would carry no avatar until then.
The decision is how the URL reaches account later. Media already publishes `media.asset.processed.v1` (with the public variants and their URLs) and `media.asset.rejected.v1`.

## Decision

1. **Account consumes `media.asset.processed.v1` and `media.asset.rejected.v1`** (README 5.6) and keeps the URL itself (event-carried state transfer). Reading a profile never calls media.
2. **The URL is stored only if the event's asset id is still the one the user has linked** (and the URL differs). A user who picked another asset meanwhile is not changed, and an event for a user who does not exist (or was deleted) is ignored. Only the purposes `AVATAR` and `BANNER` matter; any other purpose is skipped.
3. **A processed avatar writes a new `profile-updated` event** in the same transaction (the snapshot has `avatarUrl`); a banner does not. The audit row has no actor (a system action).
4. **A rejected asset removes the link only while it has no URL yet.** An image that is already shown is not taken away by a late message.
5. **If the event comes before the link** (processing can finish before the user's `PUT`), nothing happens, and the `PUT` finds the asset `READY` with its variants when it asks media, as before.
6. **Consumer mechanics are those of README 5.6:** retry topics, a dead-letter topic and a dedupe on `event-id`, here the Redis key `dedup:account:{eventId}` (`contracts/db-schema/redis/keys.yaml`).

## Consequences

- The profile is complete without a second request from the user, and catalog learns the avatar through the existing `profile-updated` event.
- Account depends on two more topics, and its readiness view of Kafka now matters for something besides the outbox; with `outbox.relay.enabled=false` the consumer is off too.
- The URL is eventually consistent: a short time after the link, `avatarUrl` is still `null`.
- A URL is a copy: if media ever changes the URL scheme of an asset, account has to be told by an event (the asset id is the stable reference).
- No contract file changes except one Redis key; the topics, their retry and dead-letter topics, and the Avro schemas already exist.

## Alternatives considered

- **Account asks media for the URL on every profile read** (REST or gRPC, cached): no copy to keep in step, but every read depends on media being up and fast, and a cache is a copy with a worse invalidation story. Rejected.
- **Media calls account** when an asset is ready (a new endpoint on account): reverses the dependency (today account calls media), needs service credentials in media and an endpoint that is not in the account contract. Rejected.
- **The user repeats the `PUT` until the URL appears:** no new code, but a client has to poll and retry for something the system already knows. Rejected.
- **A reconciliation job in account that scans for `NULL` URLs and asks media:** a safety net rather than a design; it can be added later if events are ever lost beyond what the dead-letter topic holds.
