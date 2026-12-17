# Feature Specification: Journée chargée

**Feature Branch**: `022-heavy-day` | **Created**: 2026-12-17 | **Status**: Draft

**Input**: Demande du 2026-12-17 : être alerté quand j'utilise plus de 20 % de mon quota hebdomadaire en une journée,
surtout en début de période. Version simple retenue : un seuil fixe, sans règle de fin de semaine.

**S'appuie sur** : l'historique horaire de la [021](../021-weekly-curve/spec.md), les notifications de la 008
(`NotificationGate`, `SignalNotifier`).

## Contexte

La prévision hebdomadaire (016) ne va qu'au panneau et ne calcule rien pendant les 12 premières heures d'une période.
Une journée très gourmande en début de semaine passe donc inaperçue jusqu'à ce qu'on ouvre la carte. 100 / 7 ≈ 14 %
par jour est le rythme régulier ; 20 % par jour est le rythme d'une semaine de 5 jours sans marge.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Être prévenu d'une journée chargée (Priority: P1)

**Acceptance Scenarios**:

1. **Given** une limite hebdo à 5 % à minuit et 25 % maintenant, seuil 20, **Then** une notification « Journée chargée »
   : « Hebdo, tous modèles : 20 % de la semaine utilisés aujourd'hui. »
2. **Given** une prévision hebdo de blocage, **Then** le texte ajoute « À ce rythme, blocage <jour heure>. »
3. **Given** la notification déjà envoyée aujourd'hui pour cette limite, **Then** aucune autre ce jour-là ; le lendemain,
   elle peut revenir.
4. **Given** un reset dans la journée, **Then** la journée de la nouvelle période commence au reset, à 0 %.
5. **Given** aucun relevé de la période avant minuit (app lancée dans la journée, historique vide), **Then** aucune
   notification : la consommation du jour est inconnue.
6. **Given** l'option désactivée, **Then** aucune notification.

### User Story 2 - Régler le seuil (Priority: P2)

1. **Given** les réglages, **Then** « Me prévenir d'une journée chargée » (activé par défaut) et, dans « Avancé »,
   « Journée chargée à 20 % de la semaine » (5 à 50, pas de 5).

## Requirements *(mandatory)*

- **FR-001**: Consommation du jour = usage au dernier relevé − usage au début du jour. Le début du jour est le plus tard
  de minuit local et du début de la période (`resetsAt − 7 j`, usage 0). L'usage à minuit est interpolé entre les
  relevés horaires qui l'encadrent, comme la courbe de la semaine.
- **FR-002**: Limites concernées : hebdo tous modèles et hebdo par modèle, chacune de son côté. Jamais la fenêtre de 5 h.
- **FR-003**: Une notification par limite et par jour (en mémoire, comme la 008 : un redémarrage peut la renvoyer).
- **FR-004**: Indépendante de « Me prévenir avant un blocage » ; l'encoche et le panneau ne changent pas.
- **FR-005**: Pas de connexion réseau nouvelle ; aucun nouvel historique stocké.

## Success Criteria *(mandatory)*

- **SC-001**: Tests `HeavyDayTests` et `AlertSettingsCodableTests` verts ; suite complète verte ; traductions FR complètes.

## Hors périmètre (pour plus tard)

- Se taire en fin de semaine quand la marge suffit (`reste ≥ seuil × jours restants`).
- Pré-alerte avant le seuil ; ligne « Aujourd'hui : x % » dans le panneau ; signal dans l'encoche.
