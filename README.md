# Aura Fashion

Static menswear storefront (no build step). Files: index.html, hero.mp4, poster.jpg, supabase/setup.sql.

- Products are loaded from the Supabase table `products` (edit prices, names, add `image_url` photos there).
- Orders are saved to the table `orders`, then the customer continues on WhatsApp.
- Set your WhatsApp number in index.html (WA_NUMBER).
- If Supabase is unreachable, the page shows a built-in product list.

Deploy: push this folder to GitHub, then import the repo in Vercel (Framework: Other, no build command).

## Admin panel and CRM
- Open /admin.html on your live site.
- Run supabase/admin-setup.sql once in the Supabase SQL Editor (replace YOUR_EMAIL first), then sign up in the panel with that email.
- Keep "Confirm email" turned ON in Supabase Auth settings. Only emails listed in the admins table get access.
