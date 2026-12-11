import 'package:equatable/equatable.dart';

abstract class UserEvent extends Equatable {
  const UserEvent();
  @override
  List<Object?> get props => [];
}

// Chargement initial de l'utilisateur (au démarrage)
class UserRequested extends UserEvent {
  const UserRequested();
}

// Rechargement des données (bouton "Rafraîchir")
class UserRefreshed extends UserEvent {
  const UserRefreshed();
}
