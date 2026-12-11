# Atelier 4.1 — Programmation Asynchrone + BLoC

> Projet : `tp_synchronisation_bloc/`
> Lancer l'app : `cd tp_synchronisation_bloc` puis `flutter run`
> Lancer les tests : `flutter test`

---

## 1. Objectif du TP

Dans l'Atelier 4 (`tp_synchronisation/`), on affichait les données directement avec
`FutureBuilder` et `StreamBuilder` **dans l'écran**. Ça marche, mais l'écran fait tout :
il appelle la base de données, gère le chargement, les erreurs **et** l'affichage.

Dans l'Atelier 4.1, on sépare les rôles :

| Couche | Rôle | Fichiers |
|---|---|---|
| **Data** | D'où viennent les données (fausse BD, plus tard une vraie API) | `data/fake_database.dart`, `data/sync_repository.dart` |
| **Logique métier** | Que faire quand l'utilisateur clique, quel état afficher | `feature/user/*`, `feature/notifications/*` |
| **UI** | Afficher l'état, envoyer les actions | `home/home_screen.dart` |

Objectifs :
- Gérer l'asynchrone avec **Future** (une seule valeur plus tard) et **Stream** (plusieurs valeurs dans le temps).
- Gérer les **états** : chargement / succès / erreur / vide.
- Utiliser **BLoC** (pour le Future de l'utilisateur) et **Cubit** (pour le Stream des notifications).
- Préparer le passage à une vraie API grâce au **Repository**.

---

## 2. Étapes 1 à 3 : création du projet et dépendances

```bash
flutter create tp_synchronisation_bloc
cd tp_synchronisation_bloc
flutter pub add flutter_bloc:^8.1.4 equatable:^2.0.5
```

> ⚠️ Le PDF propose `flutter create tp_synchronisation_BLoC`. Cette commande **échoue** :
> le nom d'un projet Dart doit être en **minuscules** (avec des `_`).
> J'ai donc utilisé `tp_synchronisation_bloc`.

`pubspec.yaml` :

```yaml
dependencies:
  flutter:
    sdk: flutter
  flutter_bloc: ^8.1.4
  equatable: ^2.0.5
```

### flutter_bloc
Package (de Felix Angelov) pour faire du BLoC/Cubit en Flutter. Il fournit les widgets qui
relient l'UI aux blocs :

| Widget | Ce qu'il fait |
|---|---|
| `BlocProvider` | Crée un bloc et le rend accessible aux widgets enfants |
| `MultiBlocProvider` | Plusieurs `BlocProvider` d'un coup |
| `BlocBuilder` | **Reconstruit** l'UI à chaque nouvel état |
| `BlocListener` | **Réagit** à un état sans reconstruire (SnackBar, dialogue, navigation) |
| `BlocConsumer` | `BlocBuilder` + `BlocListener` ensemble |
| `RepositoryProvider` | Comme `BlocProvider`, mais pour un repository |

### equatable
Par défaut, Dart compare deux objets **par référence** :

```dart
const a = UserState(loading: true);   // sans Equatable
final b = UserState(loading: true);
a == b  // false ! (deux objets différents en mémoire)
```

Avec `Equatable`, on liste les champs à comparer dans `props`, et la comparaison se fait
**par valeur** → `a == b` vaut `true`.

**Pourquoi c'est utile dans BLoC ?** Quand on fait `emit(nouvelEtat)`, BLoC compare le nouvel état
avec l'ancien. S'ils sont **égaux**, il n'envoie rien et l'UI ne se reconstruit pas pour rien.
Sans Equatable, deux états identiques seraient vus comme différents → reconstructions inutiles.

---

## 3. Structure du projet

```
lib/
├── main.dart                                   → point d'entrée
├── home/home_screen.dart                       → l'écran (UI)
├── data/fake_database.dart                     → fausse source de données (Future + Stream)
├── data/sync_repository.dart                   → interface Repository + implémentation
├── feature/user/user_event.dart                → événements du UserBloc
├── feature/user/user_state.dart                → état du UserBloc
├── feature/user/user_bloc.dart                 → le BLoC utilisateur
└── feature/notifications/notifications_cubit.dart → état + Cubit des notifications
test/
└── widget_test.dart                            → tests du BLoC et du Cubit
```

---

## 4. Étape 4 : la couche Data

### 4.1 `fake_database.dart`

```dart
Future<Map<String, String>> fetchUserData() async {
  await Future.delayed(const Duration(seconds: 2));
  if (_rng.nextInt(4) == 0) {
    throw Exception('Serveur indisponible (503). Réessayez.');
  }
  return {'id': '123', 'name': 'John Doe', 'email': 'john.doe@example.com'};
}
```

- `Future<...>` : la fonction renverra **une** valeur, mais **plus tard**.
- `async` / `await` : on « attend » 2 secondes sans bloquer l'application (simule le réseau).
- `_rng.nextInt(4)` donne 0, 1, 2 ou 3 → `== 0` arrive 1 fois sur 4 → **25 % d'erreur**.
  C'est volontaire : ça permet de tester l'affichage de l'erreur.
- `throw Exception(...)` : dans une fonction `async`, une exception devient un **Future en erreur**.
  Celui qui fait `await` peut l'attraper avec `try/catch`.

```dart
Stream<String> fetchNotifications() async* {
  for (int i = 1; i <= 5; i++) {
    await Future.delayed(const Duration(seconds: 1));
    if (i == 3 && _rng.nextInt(5) == 0) {
      throw Exception('Erreur de streaming (perte réseau).');
    }
    yield 'Notification $i';
  }
}
```

- `Stream<String>` : **plusieurs** valeurs qui arrivent les unes après les autres.
- `async*` (avec étoile) : fonction **génératrice** de Stream.
- `yield` : « envoie cette valeur dans le flux » (sans arrêter la fonction, contrairement à `return`).
- 1 notification par seconde, 5 au total, puis le Stream se **termine** tout seul.
- À la 3ᵉ notification, 1 chance sur 5 (20 %) que le flux plante → on teste `onError`.

| | Future | Stream |
|---|---|---|
| Nombre de valeurs | 1 | 0, 1, 2, … |
| Mot-clé | `async` + `return` | `async*` + `yield` |
| Comment le lire | `await` | `listen(...)` ou `await for` |
| Exemple | Charger un profil | Chat, notifications, GPS |

### 4.2 `sync_repository.dart` — le pattern Repository

```dart
abstract class SyncRepository {
  Future<Map<String, String>> getUser();
  Stream<String> notifications();
}

class FakeSyncRepository implements SyncRepository {
  final FakeDatabase db;
  FakeSyncRepository(this.db);

  @override
  Future<Map<String, String>> getUser() => db.fetchUserData();
  @override
  Stream<String> notifications() => db.fetchNotifications();
}
```

- `SyncRepository` est un **contrat** (classe abstraite) : « je sais donner un user et des notifications ».
- `FakeSyncRepository` respecte ce contrat en utilisant la fausse BD.
- Le BLoC et le Cubit ne connaissent **que** `SyncRepository`, jamais `FakeDatabase`.

**Intérêt :** le jour où on a une vraie API, on écrit juste
`class HttpSyncRepository implements SyncRepository { ... }` avec le package `http`,
et on change **une seule ligne** dans `home_screen.dart`. Le BLoC, le Cubit et l'UI ne changent pas.
C'est aussi grâce à ça que les tests peuvent utiliser un faux repository (voir §9).

---

## 5. Étape 5 : la fonctionnalité User avec BLoC (Future)

**BLoC = Event → Logique → State**

```
   UI ──(Event)──▶ BLoC ──(appel async)──▶ Repository
    ▲                │
    └────(State)─────┘
```

### 5.1 `user_event.dart` — ce qui peut se passer

```dart
abstract class UserEvent extends Equatable {
  const UserEvent();
  @override
  List<Object?> get props => [];
}

class UserRequested extends UserEvent { const UserRequested(); }
class UserRefreshed extends UserEvent { const UserRefreshed(); }
```

- `UserEvent` : classe mère de tous les événements de l'utilisateur.
- `props => []` : ces événements n'ont aucune donnée, donc deux `UserRequested()` sont égaux.
  (Si un événement avait un `id`, on écrirait `props => [id]`.)
- `const` : les objets sont immuables et Dart peut les réutiliser.
- `UserRequested` : premier chargement (au démarrage).
- `UserRefreshed` : rechargement (bouton « Rafraîchir user »).

### 5.2 `user_state.dart` — ce que l'écran doit afficher

```dart
class UserState extends Equatable {
  final bool loading;
  final Map<String, String>? data;
  final String? error;

  const UserState({this.loading = false, this.data, this.error});

  factory UserState.initial() => const UserState();
  factory UserState.loading() => const UserState(loading: true);
  factory UserState.success(Map<String, String> user) => UserState(data: user);
  factory UserState.failure(String message) => UserState(error: message);

  @override
  List<Object?> get props => [loading, data, error];
}
```

- Un seul objet avec 3 champs. Le `?` veut dire « peut être `null` ».
- Les **constructeurs `factory`** donnent des noms clairs aux 4 situations :

| Étape | État | loading | data | error | Affichage |
|---|---|---|---|---|---|
| 1. Démarrage | `UserState.initial()` | false | null | null | « Aucune donnée. » |
| 2. Chargement | `UserState.loading()` | **true** | null | null | `CircularProgressIndicator` |
| 3. Succès | `UserState.success(user)` | false | **{...}** | null | Carte avec nom + email |
| 4. Échec | `UserState.failure(msg)` | false | null | **"..."** | « Erreur : ... » + SnackBar |

- `props => [loading, data, error]` : deux `UserState` avec les mêmes valeurs sont égaux.

### 5.3 `user_bloc.dart` — le cœur

```dart
class UserBloc extends Bloc<UserEvent, UserState> {
  final SyncRepository repo;

  UserBloc(this.repo) : super(UserState.initial()) {
    on<UserRequested>(_onLoad);
    on<UserRefreshed>(_onLoad);
  }

  Future<void> _onLoad(UserEvent event, Emitter<UserState> emit) async {
    emit(UserState.loading());
    try {
      final user = await repo.getUser();
      emit(UserState.success(user));
    } catch (e) {
      emit(UserState.failure(e.toString()));
    }
  }
}
```

Ligne par ligne :
- `Bloc<UserEvent, UserState>` : ce bloc **reçoit** des `UserEvent` et **émet** des `UserState`.
- `super(UserState.initial())` : l'état de départ (rien de chargé).
- `on<UserRequested>(_onLoad)` : « quand je reçois `UserRequested`, j'exécute `_onLoad` ».
  Même chose pour `UserRefreshed` → les deux événements font le même travail.
- `emit(...)` : envoie un nouvel état à l'UI, qui se reconstruit.
- `emit(UserState.loading())` : on prévient d'abord l'UI que ça charge.
- `await repo.getUser()` : on attend la réponse (2 s).
- Si ça marche → `success(user)`. Si `getUser()` lance une exception → `catch` → `failure(message)`.

**Flux complet :**
```
UI : add(UserRequested())
        ↓
UserBloc reçoit l'événement
        ↓
emit(UserState.loading())        → l'UI affiche le spinner
        ↓
await repo.getUser()             → 2 secondes
        ↓
  succès → emit(UserState.success(user))   → l'UI affiche la carte
  erreur → emit(UserState.failure(msg))    → l'UI affiche l'erreur + SnackBar
```

| Élément | Rôle |
|---|---|
| `UserEvent` | Ce que l'utilisateur déclenche (charger, rafraîchir) |
| `UserState` | Ce que l'écran doit afficher |
| `UserBloc` | Fait le lien : reçoit les events, produit les states |
| `emit()` | Envoie un nouvel état à l'UI |
| `repo` | La source de données (fausse ou vraie API) |

---

## 6. Étape 6 : les Notifications avec Cubit (Stream)

**Cubit = BLoC simplifié** : pas de classes Event. L'UI appelle directement des **méthodes**
(`start()`, `stop()`), et ces méthodes font `emit(...)`.

| | Bloc | Cubit |
|---|---|---|
| Entrée | Événements (`add(UserRequested())`) | Méthodes (`cubit.start()`) |
| Code | Plus long (events + `on<...>`) | Plus court |
| Quand l'utiliser | Logique complexe, traçabilité des actions | Logique simple |

### 6.1 `NotificationsState`

```dart
class NotificationsState extends Equatable {
  final bool listening;       // est-ce qu'on écoute le flux en ce moment ?
  final List<String> items;   // notifications reçues
  final String? error;        // message d'erreur éventuel
  final bool completed;       // le flux est-il terminé normalement ?
  ...
}
```

**`copyWith`** : un état est **immuable** (tous les champs sont `final`), donc on ne le modifie pas.
On crée une **copie** en changeant seulement certains champs :

```dart
state.copyWith(listening: false)   // tout pareil, sauf listening
```

`listening ?? this.listening` veut dire : « si on m'a donné une valeur, je la prends, sinon je garde l'ancienne ».

> Remarque : pour `error`, le code écrit `error: error` (sans `??`). Donc à **chaque** `copyWith`,
> l'erreur est effacée sauf si on en passe une nouvelle. C'est voulu : une nouvelle notification
> ou un redémarrage fait disparaître l'ancienne erreur.

### 6.2 `NotificationsCubit`

```dart
void start() {
  if (state.listening) return;               // déjà en écoute → on ne relance pas

  emit(state.copyWith(listening: true, items: [], error: null, completed: false));

  _sub = repo.notifications().listen(
    (msg) => emit(state.copyWith(items: List.of(state.items)..add(msg))),
    onError: (e) => emit(state.copyWith(error: e.toString(), listening: false)),
    onDone: () => emit(state.copyWith(listening: false, completed: true)),
    cancelOnError: true,
  );
}
```

- `listen(...)` : on s'**abonne** au Stream. On obtient un `StreamSubscription` qu'on garde dans `_sub`
  pour pouvoir l'arrêter plus tard.
- **onData** `(msg) => ...` : à chaque notification, on ajoute `msg` à la liste.
- `List.of(state.items)..add(msg)` : on crée une **nouvelle** liste (copie) puis on ajoute (`..` = cascade,
  ça renvoie la liste et pas le résultat de `add`).
  **Pourquoi pas `state.items.add(msg)` ?** Parce qu'on modifierait la liste de l'ancien état :
  l'ancien et le nouvel état auraient la même liste → Equatable les verrait égaux → **l'UI ne se mettrait pas à jour**.
- **onError** : on garde le message et on arrête l'écoute.
- **onDone** : le flux est fini normalement → `completed: true`.
- `cancelOnError: true` : après une erreur, l'abonnement s'arrête tout seul.

```dart
Future<void> stop() async {
  await _sub?.cancel();
  emit(state.copyWith(listening: false));
}

@override
Future<void> close() async {
  await _sub?.cancel();
  return super.close();
}
```

- `_sub?.cancel()` : le `?.` veut dire « seulement si `_sub` n'est pas `null` ».
- `stop()` : arrêt manuel par l'utilisateur.
- `close()` : appelé automatiquement par `BlocProvider` quand l'écran est détruit.
  On annule l'abonnement pour éviter une **fuite mémoire** (sinon le Stream continuerait à appeler
  `emit` sur un Cubit fermé → erreur).

| Étape | Méthode | Effet |
|---|---|---|
| Démarrage | `start()` | Vide la liste, `listening = true`, s'abonne au Stream |
| Message reçu | onData | Ajoute la notification à `items` |
| Erreur | onError | Enregistre `error`, `listening = false` |
| Fin normale | onDone | `completed = true`, `listening = false` |
| Arrêt manuel | `stop()` | Annule l'abonnement |
| Nettoyage | `close()` | Annule l'abonnement à la destruction |

```
UI → bouton Démarrer → start()
        ↓
repo.notifications() → Stream<String>
        ↓
 "Notification 1" → emit([1])
 "Notification 2" → emit([1, 2])
 ...
 fin du flux      → emit(completed = true)
```

---

## 7. Étape 7 : l'écran `home_screen.dart`

### 7.1 Fournir le repository et les blocs

```dart
final repo = FakeSyncRepository(FakeDatabase());

return MultiRepositoryProvider(
  providers: [RepositoryProvider<SyncRepository>.value(value: repo)],
  child: MultiBlocProvider(
    providers: [
      BlocProvider(create: (ctx) => UserBloc(repo)..add(const UserRequested())),
      BlocProvider(create: (ctx) => NotificationsCubit(repo)),
    ],
    child: Builder(
      builder: (context) => Scaffold( ... ),
    ),
  ),
);
```

- `RepositoryProvider` : rend le repository disponible dans l'arbre (utile si un autre écran en a besoin).
- `UserBloc(repo)..add(const UserRequested())` : on crée le bloc **et** on lance tout de suite le
  premier chargement (le `..` renvoie le bloc, pas le résultat de `add`).
- `NotificationsCubit(repo)` : créé mais n'écoute rien tant qu'on n'appuie pas sur « Démarrer ».

#### ⚠️ Correction par rapport au PDF : le `Builder`

Dans le PDF, le `Scaffold` est directement l'enfant de `MultiBlocProvider`, et le bouton flottant fait :

```dart
onPressed: () => context.read<UserBloc>().add(const UserRefreshed()),
```

Problème : ce `context` est celui de `HomeScreen.build`, qui est **au-dessus** des `BlocProvider`.
`context.read<UserBloc>()` cherche le bloc **vers le haut** de l'arbre → il ne le trouve pas →
**`ProviderNotFoundException`** au clic sur « Rafraîchir user ».

Solution : un `Builder` donne un **nouveau `context` situé sous les providers**. Le `_Body` n'a pas
ce problème car c'est un widget séparé, avec son propre `context`, déjà placé sous les providers.

```
HomeScreen (context ❌ ne voit pas UserBloc)
 └─ MultiRepositoryProvider
     └─ MultiBlocProvider        ← UserBloc et NotificationsCubit sont ici
         └─ Builder (context ✅ voit UserBloc)
             └─ Scaffold
                 ├─ _Body (context ✅)
                 └─ FloatingActionButton
```

### 7.2 Partie User : `BlocConsumer`

```dart
BlocConsumer<UserBloc, UserState>(
  listener: (context, state) {
    if (state.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state.error!)));
    }
  },
  builder: (context, state) {
    if (state.loading) return const Center(child: CircularProgressIndicator());
    if (state.error != null) return Text('Erreur : ${state.error}');
    if (state.data == null) return const Text('Aucune donnée.');
    final u = state.data!;
    return Card(child: ListTile(title: Text(u['name']!), subtitle: Text('Email: ...')));
  },
)
```

- **listener** : pour les actions **ponctuelles** (afficher une SnackBar une fois). On ne met pas la
  SnackBar dans `builder`, car `builder` peut être rappelé plusieurs fois.
- **builder** : renvoie le widget selon l'état. L'**ordre des `if`** compte : chargement d'abord,
  puis erreur, puis vide, puis succès.
- `state.data!` : le `!` dit à Dart « je suis sûr que ce n'est pas null » (on vient de le vérifier).

### 7.3 Boutons de contrôle

```dart
onPressed: () => context.read<NotificationsCubit>().start(),
onPressed: () => context.read<NotificationsCubit>().stop(),
```

`context.read<T>()` récupère le Cubit **sans écouter** ses changements : c'est ce qu'il faut dans un
`onPressed` (on veut juste appeler une méthode). Pour écouter, on utilise `BlocBuilder` ou `context.watch`.

### 7.4 Partie Notifications : `BlocBuilder`

```dart
BlocBuilder<NotificationsCubit, NotificationsState>(
  builder: (context, state) {
    if (state.error != null) return Text('Erreur stream : ${state.error}');
    if (!state.listening && state.items.isEmpty && !state.completed) {
      return const Text('Appuyez sur "Démarrer" pour écouter le flux.');
    }
    return Column(children: [
      if (state.listening) const LinearProgressIndicator(),
      ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        ...
      ),
      if (state.completed) const Text('Flux terminé.'),
    ]);
  },
)
```

- `if (...)` **dans une liste de widgets** (collection if) : le widget n'est ajouté que si la condition est vraie.
- `LinearProgressIndicator` : barre animée tant qu'on écoute.
- `shrinkWrap: true` + `NeverScrollableScrollPhysics()` : la `ListView` est **dans** une autre `ListView`.
  Sans ça → erreur de taille infinie. Avec ça, elle prend juste la place de ses éléments et c'est la
  liste parente qui défile.

### 7.5 Note sur `ctx`, `_` et `__`

| Écriture | Signification |
|---|---|
| `(ctx) => ...` | `ctx` = `context`, juste un nom plus court |
| `(context, index)` | paramètres nommés |
| `(_, _)` | « je n'utilise pas ces paramètres » |

> Le PDF écrit `(_, __)` : c'était obligatoire avant Dart 3.7 (deux paramètres ne pouvaient pas
> avoir le même nom). Depuis Dart 3.7, `_` est un vrai « joker » et peut être répété : `(_, _)`.
> `flutter analyze` signale `__` comme inutile, c'est pourquoi j'ai mis `(_, _)`.

---

## 8. Étape 8 : `main.dart`

```dart
void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Synchronisation TP',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: const HomeScreen(),
    );
  }
}
```

Point d'entrée classique : `runApp` lance l'app, `MaterialApp` donne le thème Material, `HomeScreen` est l'écran d'accueil.

---

## 9. Tests (bonus)

Comme le `FakeDatabase` est **aléatoire** (25 % / 20 % d'erreur), on ne peut pas le tester de façon fiable.
Grâce au Repository, on crée un `TestRepository` dont **on choisit** s'il réussit ou échoue :

```dart
class TestRepository implements SyncRepository {
  final bool fail;
  ...
}
```

Tests écrits dans `test/widget_test.dart` :

| Test | Vérifie |
|---|---|
| UserBloc succès | états émis = `loading` puis `success(user)` |
| UserBloc échec | états émis = `loading` puis `failure` avec le message |
| Cubit flux complet | `items == ['A', 'B']`, `completed == true` |
| Cubit erreur | `error` contient le message, `listening == false` |

Résultat : `flutter test` → **All tests passed (4/4)**. `flutter analyze` → **No issues found**.

Remarquer que `expect(bloc.state, UserState.initial())` fonctionne **grâce à Equatable** :
sans lui, deux objets `UserState` différents ne seraient jamais égaux.

---

## 10. Scénarios à tester à la main

1. **Lancement** : spinner 2 s → carte « John Doe » (ou, 1 fois sur 4, « Erreur : ... » + SnackBar).
2. **Rafraîchir user** : spinner → nouveau résultat (relancer jusqu'à voir une erreur).
3. **Démarrer** : barre de progression, une notification par seconde, puis « Flux terminé. ».
4. **Démarrer** puis **Arrêter** au milieu : la liste s'arrête, la barre disparaît.
5. **Démarrer** plusieurs fois : parfois « Erreur stream : ... » à la 3ᵉ notification.
6. **Démarrer** pendant une écoute en cours : rien ne se passe (`if (state.listening) return;`).

---

## 11. Comparaison Atelier 4 / Atelier 4.1

| | Atelier 4 (FutureBuilder / StreamBuilder) | Atelier 4.1 (BLoC / Cubit) |
|---|---|---|
| Où est la logique ? | Dans l'écran | Dans le Bloc / Cubit |
| Rafraîchir | Difficile (il faut un StatefulWidget) | `add(UserRefreshed())` |
| Arrêter un stream | Impossible simplement | `stop()` |
| Tester sans UI | Non | Oui (voir §9) |
| Changer de source de données | Modifier l'écran | Changer le Repository |
| Quantité de code | Moins | Plus, mais mieux organisé |

**À retenir :**
- **Future** = 1 valeur plus tard, **Stream** = plusieurs valeurs dans le temps.
- **BLoC** : Event → logique → State. **Cubit** : méthode → State.
- **Equatable** : comparer les états par valeur → pas de reconstruction inutile.
- **États immuables** + `copyWith` + nouvelle liste à chaque fois.
- **Repository** : l'UI et la logique ne savent pas d'où viennent les données.
- Toujours **annuler les abonnements** (`cancel()`) dans `close()`.
