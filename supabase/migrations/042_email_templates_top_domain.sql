-- skylineglobaltrust - Migration 042
-- Point all stored email template footers at the new support address/domain.

update public.email_templates
set subject   = replace(subject,   'skylineglobaltrust.com', 'skylineglobaltrust.top'),
    heading   = replace(heading,   'skylineglobaltrust.com', 'skylineglobaltrust.top'),
    body_html = replace(body_html, 'skylineglobaltrust.com', 'skylineglobaltrust.top'),
    updated_at = now()
where subject like '%skylineglobaltrust.com%'
   or heading like '%skylineglobaltrust.com%'
   or body_html like '%skylineglobaltrust.com%';
