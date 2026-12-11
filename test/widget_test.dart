import 'package:flutter_test/flutter_test.dart';
import 'package:tp_synchronisation_bloc/data/sync_repository.dart';
import 'package:tp_synchronisation_bloc/feature/notifications/notifications_cubit.dart';
import 'package:tp_synchronisation_bloc/feature/user/user_bloc.dart';
import 'package:tp_synchronisation_bloc/feature/user/user_event.dart';
import 'package:tp_synchronisation_bloc/feature/user/user_state.dart';

// Faux repository SANS hasard : on choisit nous-mêmes s'il réussit ou échoue.
class TestRepository implements SyncRepository {
  final bool fail;
  TestRepository({this.fail = false});

  @override
  Future<Map<String, String>> getUser() async {
    if (fail) throw Exception('boom');
    return {'id': '1', 'name': 'Test', 'email': 't@t.com'};
  }

  @override
  Stream<String> notifications() async* {
    yield 'A';
    yield 'B';
    if (fail) throw Exception('stream cassé');
  }
}

void main() {
  test('UserBloc : loading puis success', () async {
    final bloc = UserBloc(TestRepository());
    expect(bloc.state, UserState.initial());

    final states = bloc.stream.take(2).toList();
    bloc.add(const UserRequested());

    expect(await states, [
      UserState.loading(),
      UserState.success({'id': '1', 'name': 'Test', 'email': 't@t.com'}),
    ]);
    await bloc.close();
  });

  test('UserBloc : loading puis failure', () async {
    final bloc = UserBloc(TestRepository(fail: true));
    final states = bloc.stream.take(2).toList();
    bloc.add(const UserRefreshed());

    final result = await states;
    expect(result.first, UserState.loading());
    expect(result.last.error, contains('boom'));
    await bloc.close();
  });

  test('NotificationsCubit : reçoit le flux puis completed', () async {
    final cubit = NotificationsCubit(TestRepository());
    cubit.start();
    await cubit.stream.firstWhere((s) => s.completed);

    expect(cubit.state.items, ['A', 'B']);
    expect(cubit.state.listening, false);
    await cubit.close();
  });

  test('NotificationsCubit : erreur dans le flux', () async {
    final cubit = NotificationsCubit(TestRepository(fail: true));
    cubit.start();
    await cubit.stream.firstWhere((s) => s.error != null);

    expect(cubit.state.error, contains('stream cassé'));
    expect(cubit.state.listening, false);
    await cubit.close();
  });
}
