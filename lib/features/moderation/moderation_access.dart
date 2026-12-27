import 'moderation_screen.dart';

/// Tek bir kaynaktan moderatör görünürlüğü/yetki kontrolü sağlar.
/// UI linkleri bu provider'ı kullanır; ModerationScreen ayrıca kendi gate'ini korur.
final moderationAccessProvider = isModeratorProvider;
