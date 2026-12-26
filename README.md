# KAY PAM - Platfòm imobilye Gonaïves (v2)

Node.js, Express, PostgreSQL (Neon), Neon Object Storage, Render, Bootstrap 5.3.

## Sa ki fèt nan v2
- Sekirite: pèsonn pa ka enskri kòm admin; kont admin an soti sèlman nan ADMIN_EMAIL / ADMIN_PASSWORD
- Filigran (KAY PAM, non propriétè, zòn) ekri andedan chak foto anvan li monte
- Paj detay (annonce.html), galri, videyo, GPS, OpenStreetMap, bouton Kontakte
- Chat an tan reyèl (Server-Sent Events), mesaj ki poko li, repons rapid
- Peyman manyèl Natcash / Moncash: deklarasyon tranzaksyon, validasyon admin
- Panel admin: peyman, anons (VIP, kache, efase), itilizatè
- Retire fo estatistik, fo temwayaj ak fòm nouvèl ki pa t fè anyen

## Varyab obligatwa (Render > Environment)
DATABASE_URL, JWT_SECRET (16 karaktè minimòm), ADMIN_EMAIL, ADMIN_PASSWORD (8 minimòm),
AWS_ENDPOINT_URL_S3, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_REGION, S3_BUCKET

Pa janm ekri modpas nan kòd la oswa nan README a. Panel admin: /admin.html

## Lanse
    npm install
    node server.js        # tab yo kreye / mete ajou pou kont yo
    node seed-demo.js     # opsyonèl: anons demonstrasyon

## Limit ou dwe konnen
- Filigran an fèt nan navigatè a. Videyo yo gen sèlman yon filigran sou ekran an.
- Foto ki te monte anvan v2 yo gen sèlman filigran sou ekran an.
- Plan gratis Render dòmi lè pa gen vizit; premye chajman an ka pran tan.

## Sa ki rete
- Modifye yon anons ki deja pibliye
- Reyinisyalize modpas
- Notifikasyon lè aplikasyon an fèmen
