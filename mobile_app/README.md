# Ukb_Service mobile

Application Flutter Android/iOS pour consulter, publier et afficher les coupons servis par `ukb_api.php`.

## Démarrage avec XAMPP

1. Démarrer Apache et MySQL depuis XAMPP, puis vérifier que la base `ukb_service_db` et les tables attendues par l’API sont créées.
2. Importer dans `ukb_service_db`, dans l’ordre, `../database/001_user_sessions.sql`, `../database/002_app_features.sql`, `../database/003_google_sign_in.sql`, `../database/004_network_activity.sql`, `../database/005_network_followers.sql`, `../database/006_coupon_authors.sql`, `../database/007_network_capacity.sql`, `../database/008_profile_photos.sql`, `../database/009_coupon_payments.sql`, `../database/010_coupon_comments_network_moderation.sql`, `../database/011_creator_wallet_withdrawals.sql`, `../database/012_phone_only_auth.sql`, `../database/013_manual_coupon_payments.sql`, `../database/014_manual_receipts_and_hidden_history.sql`, `../database/015_network_call_invitations.sql`, `../database/016_single_use_call_join.sql`, `../database/017_referrals_network_wins.sql`, `../database/018_network_coupon_win_collation.sql`, `../database/019_network_message_visibility.sql`, `../database/020_public_moments_and_voice_duration.sql`, `../database/021_daily_sports_cache.sql` et `../database/022_public_moment_large_text.sql`.
3. Depuis le dossier `mobile_app`, lancer :

   ```powershell
   flutter pub get
   flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080/ukb_service/ukb_api.php
   ```

`10.0.2.2` permet à l’émulateur Android d’atteindre Apache sur le PC hôte (port `8080` sous cette configuration XAMPP). Sur un téléphone, utiliser l’IPv4 du PC connecté au même Wi-Fi ou point d’accès. L’accès HTTP non chiffré est activé dans le manifeste Android pour ce scénario local; limiter son utilisation à un réseau de confiance et préférer HTTPS pour une mise en ligne publique.

La tuile « Nos pronostics » utilise uniquement API-Football. Pour XAMPP, ajouter la variable suivante dans le bloc `<VirtualHost>` du site (ou la configuration Apache correspondante), en remplaçant la valeur par la clé obtenue, puis redémarrer Apache :

```apache
SetEnv API_FOOTBALL_KEY "VOTRE_CLE_API_FOOTBALL"
```

La clé ne doit jamais être ajoutée à Flutter, à l’APK ou aux publications. La migration `../database/021_daily_sports_cache.sql` active un cache de six heures. Pour limiter les erreurs de quota, l’application demande les analyses des sept premiers matchs; l’échec de la requête de cotes ne masque pas les matchs. Les cotes peuvent dépendre du forfait ou être temporairement limitées (HTTP 429). Ouvrir un match affiche son championnat, son tour, son stade, les analyses reçues et les marchés/cotes disponibles auprès d’API-Football. Pour combiner plusieurs matchs, chaque match ne peut avoir qu’une option et toutes les sélections utilisent le même bookmaker; la cote totale est le produit des cotes sélectionnées. Un coupon UKB créé depuis ces sélections est un aperçu à reproduire chez le bookmaker, pas un ticket ni un code officiel de bookmaker.

La migration `../database/022_public_moment_large_text.sql` agrandit le champ des textes Moments; la limite applicative de 4 000 caractères est supprimée. Les limites générales de taille de requête du serveur continuent de s’appliquer.

Pour compiler une APK destinée à un téléphone sur ce réseau, depuis `mobile_app`, remplacer l’adresse par l’IPv4 actuelle du PC :

```powershell
flutter build apk --release --dart-define=API_BASE_URL=http://ADRESSE_IP_DU_PC:8080/ukb_service/ukb_api.php
```

Le fichier généré se trouve dans `build/app/outputs/flutter-apk/app-release.apk`. Pour obtenir le nom demandé et le retrouver dans les deux dossiers de sortie :

```powershell
Copy-Item build\app\outputs\flutter-apk\app-release.apk build\app\outputs\flutter-apk\Ukb_Service.apk -Force
Copy-Item build\app\outputs\flutter-apk\Ukb_Service.apk build\app\outputs\apk\release\Ukb_Service.apk -Force
```

Si le pare-feu Windows bloque la connexion du téléphone, exécuter cette commande dans PowerShell en tant qu’administrateur ; elle limite l’accès au sous-réseau local :

```powershell
New-NetFirewallRule -DisplayName 'Ukb_Service XAMPP API (LAN test)' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8080 -RemoteAddress LocalSubnet -Profile Any
```

Les liens partagés pour rejoindre un réseau ou s’inscrire avec un parrainage utilisent le schéma `ukbservice://` (par exemple `ukbservice://network/CODE` et `ukbservice://referral/CODE`). L’application doit être installée pour ouvrir ces liens; sans domaine HTTPS, aucun lien web de secours n’est disponible. Un code de parrainage ouvert avant l’inscription est conservé jusqu’à la création du compte.

Pour une version distribuée, fournir l’URL HTTPS publique de l’API :

```powershell
flutter build apk --dart-define=API_BASE_URL=https://votre-domaine.example/ukb_api.php
```

## Préparation Railway

Le `composer.json` à la racine permet à Railpack de détecter l’API PHP; ses dépendances de plateforme déclarent PDO MySQL, cURL et Fileinfo. Ajouter un service MySQL Railway, puis référencer dans le service PHP les variables `MYSQLHOST`, `MYSQLPORT`, `MYSQLDATABASE`, `MYSQLUSER` et `MYSQLPASSWORD` du service de base de données. Le code conserve ses valeurs locales XAMPP par défaut si ces variables ne sont pas définies.

Monter un volume persistant sur `/app/uploads` pour les photos, captures, vocaux et moments publics, et définir `UKB_PRIVATE_RECEIPT_DIR=/app/uploads/manual_payment_receipts` pour les reçus privés. Le `Caddyfile` bloque l’accès direct aux captures de coupons, reçus et fichiers audio; les reçus ne sont servis que par une route API authentifiée. Importer les migrations `../database/001_user_sessions.sql` à `../database/022_public_moment_large_text.sql` dans l’ordre dans la base Railway. Définir `API_FOOTBALL_KEY` dans l’environnement du service PHP si les matchs et cotes API-Football sont utilisés. Les données XAMPP ne sont pas copiées automatiquement.

Après avoir généré un domaine public HTTPS Railway, compiler l’application avec `flutter build apk --release --dart-define=API_BASE_URL=https://VOTRE-DOMAINE/ukb_api.php`. Le paiement manuel envoie le client vers le numéro enregistré par l’auteur; le client transmet la référence et une capture de reçu. Le reçu est conservé dans un dossier privé et visible uniquement par l’acheteur et l’auteur. Après avoir vérifié le reçu et la réception du transfert, l’auteur confirme le paiement; le coupon est débloqué et le montant apparaît comme crédit non retirable dans son compte. Les ventes automatiques FeexPay nécessitent toujours `FEEXPAY_API_KEY` et `FEEXPAY_SHOP_ID` côté serveur; ces secrets ne doivent pas être placés dans le dépôt ou l’APK.

Le forfait gratuit Railway inclut actuellement un crédit d’usage limité et peut endormir les services inactifs; vérifier les tarifs et les limites avant la publication.

L’inscription demande un nom complet, un numéro international unique et un mot de passe d’au moins six caractères; la connexion se fait avec le numéro et le mot de passe. Aucun e-mail ni connexion Google n’est utilisé. Aucun service d’envoi OTP SMS/WhatsApp n’étant configuré, le numéro n’est pas vérifié par code. Le code PIN local, s’il est défini, est demandé chaque fois que l’utilisateur revient dans l’application et à sa réouverture. Le backend permet aussi la consultation et la publication des coupons. Les visiteurs non inscrits voient seulement un aperçu des publications; ils doivent créer un compte ou se connecter pour afficher les détails du coupon. Les coupons payants masquent leur code et leur capture dans l’API; le dossier de captures est privé et l’accès direct à l’image est refusé. Un auteur peut supprimer ses propres coupons. La migration 006 associe les anciens coupons aux comptes seulement lorsque le nom du publieur correspond sans ambiguïté.

Les réseaux peuvent être partagés depuis leur écran avec un lien `ukbservice://network/CODE`; toucher le lien dans une carte ouvre directement le réseau. « Rejoindre » un réseau (accès membre) et « Suivre » un réseau (abonnement) sont deux actions distinctes. Les actions de gestion, de publication, de discussion et d’appel sont regroupées dans le menu en haut à droite de l’écran du réseau. Le créateur voit le nombre et la liste des abonnés, peut fermer ou rouvrir les adhésions, consulter les membres, bloquer un membre et supprimer son réseau. Les nouveaux membres ne peuvent pas rejoindre un réseau fermé; ses membres actuels gardent leur accès. Seul le créateur peut publier des coupons dans son réseau; les autres membres peuvent discuter par texte et messages vocaux, et rejoindre les appels audio/vidéo LiveKit. Un vocal enregistré reste en attente jusqu’au clic sur Envoyer. Les messages peuvent être supprimés par glissement : un auteur supprime son message pour tous, tandis que le message d’un autre membre est masqué uniquement pour la personne qui le supprime. Le créateur peut publier et supprimer les preuves illustrées de coupons gagnés; les membres peuvent les consulter et y réagir avec des emojis. L’historique partagé présente les 100 derniers messages du réseau à tous ses membres, sauf ceux supprimés par leur auteur ou masqués par le membre connecté, même si leur auteur a quitté le réseau. Les coupons réseau et leurs captures sont réservés aux membres; les publications doivent inclure une capture JPG, PNG ou WebP de 10 Mo maximum. Les vocaux sont servis uniquement aux membres du réseau. Les membres connectés peuvent commenter les coupons; les commentaires et la publication d’un commentaire sur un coupon de réseau sont réservés aux membres du réseau concerné. Un commentaire peut être supprimé par son auteur, l’auteur du coupon, le créateur du réseau ou un administrateur.

La page « Découvrir » utilise l’image `assets/discover_background.jpeg` comme fond légèrement flouté et éclairci pour garder le texte lisible. Les écrans de création de réseau et de publication utilisent `assets/create_publish_background.jpeg`, légèrement flouté sous un voile clair. Les codes de coupon sont copiables seulement lorsqu’ils sont visibles et débloqués; les codes d’invitation des réseaux sont copiables depuis leur écran, leur carte ou le dialogue de création. Après une nouvelle inscription, l’image `assets/services_promotion.jpeg` apparaît en petite affiche centrée au-dessus de l’accueil et bloque les interactions jusqu’au clic sur ×; elle arrive avec une légère animation d’élévation et une ombre. À chaque ouverture de l’onglet « Réseaux », l’image `assets/network_promotion.jpeg` s’affiche de la même façon en superposition et doit être fermée avant d’utiliser l’onglet. La page Notifications utilise `assets/notifications_background.jpeg` en fond légèrement flouté. L’accès aux fonctions d’administration est réservé aux comptes dont le rôle serveur est `ADMIN`; l’écran admin actuellement disponible permet de gérer les demandes de retrait.

L’onglet Historique présente les activités importantes du compte connecté : coupons et preuves publiés, réseaux créés, rejoints ou suivis, achats, ventes et demandes de retrait. Chaque entrée peut être masquée individuellement pour cet utilisateur; cela ne supprime pas les écritures de paiement ou les autres données serveur. Les notifications d’activité couvrent les inscriptions, publications, abonnements et adhésions aux réseaux. Les notifications de nouveau coupon et de nouveau message se marquent comme lues au premier toucher; un toucher suivant ouvre le coupon ou la discussion associés. Lorsqu’un membre lance un appel audio ou vidéo, les autres membres reçoivent une notification avec son nom et un bouton « Rejoindre l’appel », qui ouvre la même salle LiveKit. Ces notifications sont actualisées périodiquement quand l’application est ouverte; elles ne sont pas envoyées en notification système lorsque l’application est fermée. Les appels audio/vidéo nécessitent un serveur LiveKit accessible sur Internet. L’onglet « Moments », placé à droite de « Publier », permet à chaque membre connecté de diffuser publiquement du texte, une photo ou une vidéo avec une légende facultative; les publications sont consultables sans connexion. Les photos sont limitées à 10 Mo et les vidéos à 30 Mo. Dans la discussion des réseaux, le chronomètre vocal s’arrête uniquement quand l’utilisateur le décide; les vocaux envoyés affichent leur durée et l’heure d’envoi, sans date. La taille d’un vocal est limitée à 30 Mo (environ une heure à la qualité d’enregistrement actuelle), conformément aux limites PHP locales.

Chaque nouvel appel réseau utilise une nouvelle salle, et chaque invitation ne peut être acceptée qu’une fois par destinataire. Appliquer les migrations `../database/015_network_call_invitations.sql` et `../database/016_single_use_call_join.sql` dans l’ordre.

Pour activer LiveKit, configurer `LIVEKIT_URL` (URL `wss://` du serveur), `LIVEKIT_API_KEY` et `LIVEKIT_API_SECRET` dans l’environnement du serveur PHP. Pour XAMPP, les définir avec `SetEnv` dans la configuration Apache, puis redémarrer Apache. Garder la clé et le secret uniquement sur le serveur; l’API émet des jetons de salle temporaires après authentification. Sans ces variables et un serveur LiveKit joignable, les appels répondent explicitement qu’ils ne sont pas configurés.

Les options de paiement sont choisies selon l’indicatif international enregistré. TMoney et Moov/Flooz au Togo utilisent FeexPay; les autres prestataires restent à venir. L’API PHP lit `FEEXPAY_API_KEY` et `FEEXPAY_SHOP_ID` depuis l’environnement du serveur Apache; ne jamais placer la clé dans Flutter ou dans l’APK. Pour XAMPP, configurer ces deux variables dans la configuration Apache (`SetEnv FEEXPAY_API_KEY "..."` et `SetEnv FEEXPAY_SHOP_ID "..."`), puis redémarrer Apache.

Les créateurs de réseau disposent d’un solde alimenté uniquement par les achats validés de leurs coupons payants de réseau. Le crédit est inscrit une seule fois après confirmation FeexPay; les paiements validés antérieurs à la migration 011 sont repris lorsqu’ils sont encore associés à leur coupon et à leur réseau. Une demande de retrait réserve le montant demandé (minimum 500 FCFA). Les frais sont retenus sur ce montant : 10 % de 500 à 1 000 FCFA, 15 % de 1 001 à 4 999 FCFA, puis 10 % à partir de 5 000 FCFA. L’administrateur peut approuver ou refuser une demande; un refus restitue le montant réservé. Les liens FeexPay actuellement configurés servent à la collecte, pas au décaissement : une demande approuvée reste donc en attente et n’est jamais présentée comme payée tant que l’API de retrait n’est pas intégrée.

Lors d’un achat TMoney/Flooz, l’utilisateur confirme le pays et saisit le numéro togolais de paiement; le numéro du profil est proposé par défaut et peut être modifié. Seul le Togo est disponible tant que les endpoints FeexPay des autres pays ne sont pas configurés. En cas de refus, l’application affiche le motif renvoyé par le prestataire lorsqu’il est exploitable.

Configurer le webhook FeexPay sur `https://votre-domaine/ukb_service/ukb_api.php?action=feexpay_webhook`. Il doit être publiquement accessible en HTTPS; une adresse locale ou une IP privée du réseau ne peut pas recevoir les rappels du prestataire. Chaque demande inclut un `callback_info` aléatoire lié à la transaction; le serveur vérifie ce jeton, le montant et le numéro avant de confirmer l’achat et de débloquer le code du coupon. Un retour `PENDING` du endpoint de paiement ne débloque rien.

Après une première connexion, la session est conservée de façon sécurisée sur l’appareil et restaurée à la réouverture; il n’est pas nécessaire de se reconnecter à chaque sortie. La session serveur expire après 30 jours ou peut être terminée par une déconnexion explicite. Dans « Verrouillage par code PIN », le code à six chiffres peut être activé ou désactivé pour chaque compte sur l’appareil. Le code est conservé quand le verrouillage est désactivé, et il peut être réactivé depuis le même réglage. Quand il est activé, il est demandé à la réouverture et au retour dans l’application après un passage en arrière-plan.

La suppression définitive du compte se trouve dans « Paramètres du compte » et exige une confirmation par mot de passe. Les coupons, preuves de gain, commentaires, messages et données de réseau personnel de l’utilisateur sont supprimés; les historiques de paiement et de retrait sont conservés avec les coordonnées personnelles anonymisées. Pour protéger les autres membres, les réseaux détenus doivent être supprimés séparément. La suppression est également refusée tant qu’un paiement, un retrait ou un solde créateur reste à régler. Le dernier compte `ADMIN` ne peut pas être supprimé.

Le créateur d’un réseau peut publier une preuve illustrée de coupon gagné. Les membres voient la capture et peuvent réagir avec des emojis; les preuves et leurs images sont réservées aux membres. La tuile « Parrainage » affiche le nombre d’inscrits et donne accès au lien et à la liste des filleuls.
