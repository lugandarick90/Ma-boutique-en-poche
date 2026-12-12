# Ma boutique en poche

Application de gestion de boutique installable sur Android et iPhone (PWA) :
ventes en dollars ou en francs congolais, mobile money, crédits clients, stock, achats,
charges, résultats, rapport du jour, factures WhatsApp, export Excel et sauvegarde.

Elle fonctionne **hors connexion** et, avec un compte, **synchronise** les données entre
tous les téléphones de la boutique grâce à [Supabase](https://supabase.com).

## Installer sur un téléphone

- **Android (Chrome)** : ouvrir le lien de l'application, puis toucher « Installer »
  (bandeau dans l'application ou menu ⋮ → « Installer l'application »).
- **iPhone (Safari)** : ouvrir le lien dans Safari, toucher **Partager**,
  puis **« Sur l'écran d'accueil »**.

## Mettre en place la synchronisation (une seule fois)

1. Créer un compte gratuit sur supabase.com, puis un projet (région la plus proche, par exemple Europe).
2. Dans le projet : **SQL Editor → New query**, coller le contenu de `supabase/schema.sql`, puis **Run**.
3. **Authentication → URL Configuration** : mettre l'adresse de l'application dans **Site URL**
   (par exemple `https://<ton-compte>.github.io/ma-boutique-en-poche/`).
4. **Project Settings → API** : copier **Project URL** et la clé **anon public** dans `config.js`.

La clé « anon » est publique par conception : chaque compte ne voit que ses propres données
grâce aux règles de sécurité (RLS) de `supabase/schema.sql`.

## Comment ça marche

- Tous les téléphones de la boutique se connectent avec **le même compte** (e-mail + mot de passe).
  Ensuite, chaque employé utilise **son propre code** (Paramètres → Codes d'accès des employés),
  avec des droits selon son rôle.
- Chaque modification est gardée sur le téléphone puis envoyée dès que internet est là.
  Si deux téléphones modifient la même fiche, la dernière modification gagne.
- Sans `config.js` rempli, l'application marche en **mode local** (données sur le téléphone uniquement).

## Récupérer les données de la version Claude

Dans l'ancienne version : Paramètres → Sauvegarde et export → **Télécharger la sauvegarde complète**.
Dans cette version : Paramètres → **Restaurer une sauvegarde**.

## Publier une mise à jour

Modifier les fichiers, puis changer `VERSION` dans `sw.js` pour que les téléphones
reçoivent la nouvelle version (un bandeau « Mettre à jour » apparaît).

## Fichiers

| Fichier | Rôle |
|---|---|
| `index.html` | L'application |
| `config.js` | Réglages Supabase |
| `sw.js` | Fonctionnement hors connexion |
| `manifest.webmanifest`, `icons/` | Installation sur l'écran d'accueil |
| `vendor/supabase.js` | Bibliothèque Supabase (v2.119.2) |
| `supabase/schema.sql` | Base de données et règles de sécurité |
