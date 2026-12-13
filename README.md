# Ma boutique en poche

Application de gestion de boutique, vendue par abonnement à plusieurs commerçants, installable
sur Android et iPhone (PWA) : ventes en dollars ou en francs congolais, mobile money, crédits
clients, stock, achats, charges, résultats, rapport du jour, factures WhatsApp, export Excel.

- **Plusieurs boutiques** : chaque commerçant crée son compte et ses boutiques (succursales).
  Chaque boutique a son stock, ses ventes et son abonnement. Les données sont séparées par
  les règles de sécurité de la base (un commerçant ne voit jamais les données d'un autre).
- **Abonnement** : la première boutique d'un compte a un essai gratuit de 12 jours.
  À l'expiration, la boutique passe en lecture seule (consultation et export possibles,
  plus de ventes) jusqu'au paiement. La règle est appliquée par le serveur, pas seulement par l'appli.
- **Paiement** : automatique par Mobile Money via FlexPay (M-Pesa, Airtel Money, Orange Money,
  Afrimoney), ou manuel (le client paie à ton numéro, tu actives en 1 clic dans `admin.html`).
- **Hors connexion** : on peut vendre sans internet ; tout est envoyé au retour du réseau.

## Fichiers

| Fichier | Rôle |
|---|---|
| `index.html` | L'application des commerçants |
| `admin.html` | Ta page d'administration : boutiques, prolongations, prix, paiements, réglages |
| `config.js` | Adresse et clé publique Supabase |
| `sw.js` | Fonctionnement hors connexion (changer `VERSION` à chaque mise à jour) |
| `manifest.webmanifest`, `icons/` | Installation sur l'écran d'accueil |
| `vendor/supabase.js` | Bibliothèque Supabase (v2.119.2) |
| `supabase/schema.sql` | Base de données, règles de sécurité, fonctions d'abonnement |
| `supabase/functions/` | Fonctions serveur de paiement FlexPay (`pay-init`, `pay-check`, `pay-callback`) |

## Mise en place (une seule fois)

### 1. Supabase (base de données)
1. Créer un compte gratuit sur supabase.com, puis un projet.
2. **SQL Editor → New query** : coller `supabase/schema.sql`, puis **Run**.
3. **Authentication → URL Configuration** : mettre l'adresse de l'application dans **Site URL**.
4. **Project Settings → API** : copier **Project URL** et la clé **anon public** dans `config.js`.
   Ne jamais mettre la clé `service_role` dans l'application.

### 2. Devenir administrateur
1. Ouvrir l'application et créer ton compte (avec ton e-mail).
2. Dans **SQL Editor**, lancer (avec ton e-mail) :
   `insert into public.app_admins (user_id) select id from auth.users where email = 'ton-email@exemple.com';`
3. Ouvrir `admin.html`, se connecter et remplir les **Réglages** (taux, numéro de paiement, WhatsApp).
   Les formules sont déjà prêtes : **Mensuel 10 $** (30 jours) et **Annuel 100 $** (365 jours) ; essai gratuit : **12 jours**.

### 3. Paiement automatique FlexPay (quand tu as ton compte marchand)
1. Ouvrir un compte marchand sur flexpay.cd : tu reçois un **code marchand** et un **jeton (token)**.
2. Installer l'outil Supabase (`npm i -g supabase`), puis dans ce dossier :
   ```
   supabase login
   supabase link --project-ref <ref-du-projet>
   supabase secrets set FLEXPAY_MERCHANT=<code> FLEXPAY_TOKEN=<jeton> CALLBACK_SECRET=<mot-au-hasard-long>
   supabase functions deploy pay-init
   supabase functions deploy pay-check
   supabase functions deploy pay-callback --no-verify-jwt
   ```
   Pour tester avec l'environnement de test FlexPay, ajouter `FLEXPAY_SANDBOX_URL=<adresse de test>`.
3. Dans `admin.html` → Réglages, cocher **Paiement automatique activé**.

Les adresses et champs FlexPay utilisés viennent de la bibliothèque libre `@ngandu-dev/flexpay` (MIT) :
vérifie-les avec la documentation marchande que FlexPay te donnera. Chaque paiement est revérifié
auprès de FlexPay (montant et devise compris) avant de prolonger un abonnement.

## Trésorerie et production

- **Trésorerie** (menu Plus) : solde de chaque caisse (dollars, francs, M-Pesa, Airtel, Orange, banque), calculé à partir des ventes, encaissements, achats, paiements fournisseurs, charges et fabrications. On y saisit aussi le solde de départ, les apports et retraits, les transferts et changes entre caisses, et le comptage de caisse (l'écart est ajusté). On y gère enfin les échéances à payer (mensuelles possibles), qui deviennent des charges une fois payées, et une prévision sur 4 semaines.
- **Production** (menu Plus) : dans Stock, choisis le type « Matière première » ou « Produit fabriqué ». La fiche de fabrication donne, pour une fournée, la quantité obtenue, les matières premières et les autres coûts, puis calcule le coût de revient. Une fabrication sort les matières du stock, ajoute les produits finis au coût moyen et note les pertes. Les autres coûts sortent de la caisse choisie.

## Installer sur un téléphone
- **Android (Chrome)** : ouvrir le lien, puis « Installer » (bandeau ou menu ⋮).
- **iPhone (Safari)** : Partager → « Sur l'écran d'accueil ».

## Comment ça marche pour un commerçant
1. Il crée son compte, puis sa boutique : l'essai gratuit commence.
2. Tous les téléphones d'une boutique se connectent avec ce compte ; chaque employé a son **code**
   et son rôle (Paramètres → Codes d'accès des employés).
3. Il paie dans l'onglet **Abonnement** ; il peut ajouter d'autres boutiques (payantes dès le départ).

## Récupérer les données de la version Claude
Ancienne version : Paramètres → Sauvegarde et export → Télécharger la sauvegarde complète.
Nouvelle version : Paramètres → Restaurer une sauvegarde.

## Limites connues
- Si deux téléphones modifient la même fiche en même temps, la dernière modification gagne.
- Les codes des employés protègent l'écran du téléphone ; toute personne qui connaît le mot de
  passe du compte a accès à toutes les boutiques de ce compte.
