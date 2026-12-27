import 'package:flutter/material.dart';

import '../features/profile/profile_dashboard.dart';

class PublicProfileScreen extends StatelessWidget {
  const PublicProfileScreen({super.key, required this.userId});
  final String userId;
  @override
  Widget build(BuildContext context) => Scaffold(body: ProfileView(userId: userId));
}
