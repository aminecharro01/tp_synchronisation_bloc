import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../data/fake_database.dart';
import '../data/sync_repository.dart';
import '../feature/user/user_bloc.dart';
import '../feature/user/user_event.dart';
import '../feature/user/user_state.dart';
import '../feature/notifications/notifications_cubit.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = FakeSyncRepository(FakeDatabase());

    return MultiRepositoryProvider(
      providers: [RepositoryProvider<SyncRepository>.value(value: repo)],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (ctx) => UserBloc(repo)..add(const UserRequested())),
          BlocProvider(create: (ctx) => NotificationsCubit(repo)),
        ],
        // Builder : donne un "context" situé SOUS les BlocProvider,
        // sinon context.read<UserBloc>() ne trouverait pas le bloc.
        child: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('Synchronisation TP')),
            body: const _Body(),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => context.read<UserBloc>().add(const UserRefreshed()),
              icon: const Icon(Icons.refresh),
              label: const Text('Rafraîchir user'),
            ),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          const Text('Utilisateur', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),

          // USER (Future → BLoC)
          BlocConsumer<UserBloc, UserState>(
            listener: (context, state) {
              if (state.error != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(state.error!)),
                );
              }
            },
            builder: (context, state) {
              if (state.loading) return const Center(child: CircularProgressIndicator());
              if (state.error != null) return Text('Erreur : ${state.error}');
              if (state.data == null) return const Text('Aucune donnée.');
              final u = state.data!;
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.person),
                  title: Text(u['name']!),
                  subtitle: Text('Email: ${u['email']} — ID: ${u['id']}'),
                ),
              );
            },
          ),

          const SizedBox(height: 24),
          const Text('Notifications (Stream)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),

          // CONTROLS
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: () => context.read<NotificationsCubit>().start(),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Démarrer'),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => context.read<NotificationsCubit>().stop(),
                icon: const Icon(Icons.stop),
                label: const Text('Arrêter'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // NOTIFICATIONS (Stream → Cubit)
          BlocBuilder<NotificationsCubit, NotificationsState>(
            builder: (context, state) {
              if (state.error != null) {
                return Text('Erreur stream : ${state.error}');
              }
              if (!state.listening && state.items.isEmpty && !state.completed) {
                return const Text('Appuyez sur "Démarrer" pour écouter le flux.');
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (state.listening) const LinearProgressIndicator(),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: state.items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) => ListTile(
                      leading: const Icon(Icons.notification_important),
                      title: Text(state.items[i]),
                    ),
                  ),
                  if (state.completed)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Flux terminé.'),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
