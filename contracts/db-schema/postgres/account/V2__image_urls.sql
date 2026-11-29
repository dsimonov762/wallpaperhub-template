-- account-service: the public URLs of the avatar and the banner (README 4.2, 6.1).
-- media-service owns the images; account cannot ask it for a URL on every read (it can call media only with the caller's own
-- token, so there is no token for a gRPC call or a cache refill). So the URL is read once, from the largest variant of the asset
-- while the asset is verified, and stored next to the asset id. Variants are public and immutable (media.yaml), so a stored URL
-- does not go stale. It is NULL while the asset is still being processed: the link exists, the image is not there yet.
-- Never edit this file once applied: the next change is V3.

ALTER TABLE users
    ADD COLUMN avatar_url text,
    ADD COLUMN banner_url text,
    ADD CONSTRAINT users_avatar_url_fmt CHECK (avatar_url IS NULL OR (avatar_asset_id IS NOT NULL AND avatar_url ~ '^https?://[^[:space:]]+$' AND char_length(avatar_url) <= 2048)),
    ADD CONSTRAINT users_banner_url_fmt CHECK (banner_url IS NULL OR (banner_asset_id IS NOT NULL AND banner_url ~ '^https?://[^[:space:]]+$' AND char_length(banner_url) <= 2048));

COMMENT ON COLUMN users.avatar_url IS 'Public URL of the largest variant of avatar_asset_id; NULL without an avatar or while media is still processing it.';
COMMENT ON COLUMN users.banner_url IS 'Public URL of the largest variant of banner_asset_id; NULL without a banner or while media is still processing it.';
