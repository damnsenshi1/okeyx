-- Madde 23: mağaza ürün medyası (görsel/ses/animasyon) için herkese açık okunur
-- kova. Yazma yalnız sunucu (service role) ile yapılır; oyuncular yükleyemez.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('okeyx-store', 'okeyx-store', true, 1048576,
        array['image/png','image/webp','image/jpeg','image/gif','audio/ogg','audio/mpeg','audio/wav','application/json'])
on conflict (id) do nothing;
