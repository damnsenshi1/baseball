import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/auth/helpers/auth_validators.dart';
import '../features/profile/data/profile_repository.dart';
import '../providers/user_provider.dart';
import '../core/design/modern_widgets.dart';
import '../features/shared/models/sports_catalog.dart';
import '../core/media/profile_image_editor.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _S();
}

class _S extends ConsumerState<ProfileScreen> {
  final key = GlobalKey<FormState>();
  final name = TextEditingController(),
      username = TextEditingController(),
      bio = TextEditingController(),
      interestInput = TextEditingController();
  bool saving = false, loaded = false;
  String avatar = '', cover = '';
  List<String> interests = <String>[];
  @override
  void dispose() {
    name.dispose();
    username.dispose();
    bio.dispose();
    interestInput.dispose();
    super.dispose();
  }

  void fill() {
    if (loaded) return;
    final p = ref.read(userProfileProvider);
    if (p.id.isEmpty) return;
    name.text = p.displayName;
    username.text = p.username;
    bio.text = p.bio;
    avatar = p.avatarUrl;
    cover = p.coverUrl;
    interests = List<String>.from(p.interests);
    loaded = true;
  }

  String _cleanSportLabel(String raw) => raw.replaceFirst(RegExp(r'^\S+\s*'), '').trim();

  void _toggleInterest(String value, bool selected) {
    final clean = value.trim();
    if (clean.isEmpty) return;
    setState(() {
      if (selected) {
        if (!interests.any((x) => x.toLowerCase() == clean.toLowerCase())) interests.add(clean);
      } else {
        interests.removeWhere((x) => x.toLowerCase() == clean.toLowerCase());
      }
    });
  }

  void _addCustomInterest() {
    final clean = interestInput.text.trim();
    if (clean.isEmpty) return;
    _toggleInterest(clean, true);
    interestInput.clear();
  }

  @override
  Widget build(BuildContext c) {
    ref.listen(userProfileProvider, (_, next) {
      if (!loaded && next.id.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(fill);
        });
      }
    });
    fill();
    final profile = ref.watch(userProfileProvider);
    final scheme=Theme.of(c).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Profili Düzenle'),actions:[IconButton(onPressed:()=>Navigator.pop(c),tooltip:'Kapat',icon:const Icon(Icons.close_rounded))]),
      body: Form(key:key,child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:920),child:ListView(padding:const EdgeInsets.all(20),children:[
        LayoutBuilder(builder:(context,constraints){final bannerHeight=(constraints.maxWidth/(8/3)).clamp(145.0,230.0);return ClipRRect(borderRadius:BorderRadius.circular(30),child:SizedBox(height:bannerHeight,width:double.infinity,child:Stack(fit:StackFit.expand,children:[
          if(cover.isNotEmpty) Image.network(cover,fit:BoxFit.cover,alignment:Alignment.center,filterQuality:FilterQuality.high,errorBuilder:(_,__,___)=>DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[scheme.primary.withValues(alpha:.85),scheme.tertiary.withValues(alpha:.72)]))))
          else DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[scheme.primary.withValues(alpha:.85),scheme.tertiary.withValues(alpha:.72)]))),
          DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,Colors.black.withValues(alpha:.38)]))),
          Positioned(left:14,bottom:14,child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),decoration:BoxDecoration(color:Colors.black45,borderRadius:BorderRadius.circular(999)),child:const Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.open_with_rounded,color:Colors.white,size:16),SizedBox(width:6),Text('Kırp ve konumlandır',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:12))]))),
          Positioned(right:14,bottom:14,child:FilledButton.tonalIcon(onPressed:()=>pick(true),icon:const Icon(Icons.wallpaper_rounded),label:Text(cover.isEmpty?'Banner ekle':'Bannerı değiştir'))),
        ])));}),
        Transform.translate(offset:const Offset(0,-48),child:Center(child:Stack(clipBehavior:Clip.none,children:[Container(padding:const EdgeInsets.all(4),decoration:BoxDecoration(shape:BoxShape.circle,color:scheme.surface,boxShadow:[BoxShadow(color:scheme.primary.withValues(alpha:.25),blurRadius:24)]),child:CircleAvatar(radius:55,backgroundImage:avatar.isEmpty?null:NetworkImage(avatar),child:avatar.isEmpty?const Icon(Icons.person_rounded,size:42):null)),Positioned(right:-3,bottom:3,child:IconButton.filled(onPressed:()=>pick(false),tooltip:'Profil fotoğrafını değiştir',icon:const Icon(Icons.camera_alt_rounded,size:19))) ]))),
        Transform.translate(offset:const Offset(0,-28),child:Column(children:[Text('Profilini kendin gibi göster',style:Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w900)),const SizedBox(height:5),Text('Kimlik bilgilerini ve profil görünümünü buradan yönet.',style:TextStyle(color:scheme.onSurfaceVariant))])),
        ModernCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Temel bilgiler',style:Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900)),const SizedBox(height:16),TextFormField(controller:name,decoration:const InputDecoration(labelText:'Görünen ad',prefixIcon:Icon(Icons.badge_outlined)),validator:(v)=>AuthValidators.validateDisplayName(v??'')),const SizedBox(height:12),TextFormField(controller:username,decoration:const InputDecoration(prefixText:'@',labelText:'Kullanıcı adı',prefixIcon:Icon(Icons.alternate_email_rounded)),validator:(v)=>AuthValidators.validateUsername(v??'')),const SizedBox(height:12),TextFormField(controller:bio,maxLines:4,maxLength:160,decoration:const InputDecoration(labelText:'Bio',alignLabelWithHint:true,prefixIcon:Icon(Icons.notes_rounded),hintText:'Kendinden, takımından veya spor tutkularından bahset…'))])),
        const SizedBox(height:14),
        ModernCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Icon(Icons.interests_rounded,color:scheme.primary),const SizedBox(width:9),Text('İlgi alanların',style:Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))]),
          const SizedBox(height:6),
          Text('Profilinde görünen sporları sen seç. Bunlar akış ve öneri sistemine de sinyal verir.',style:TextStyle(color:scheme.onSurfaceVariant)),
          const SizedBox(height:14),
          Wrap(spacing:8,runSpacing:8,children:[
            for(final raw in fullSportsCatalog.map((e)=>e.sport).toSet())
              Builder(builder:(context){final clean=_cleanSportLabel(raw);final selected=interests.any((x)=>x.toLowerCase()==clean.toLowerCase());return FilterChip(label:Text(raw),selected:selected,onSelected:(v)=>_toggleInterest(clean,v));}),
          ]),
          if(interests.isNotEmpty)...[
            const SizedBox(height:12),
            Wrap(spacing:7,runSpacing:7,children:[for(final x in interests.where((x)=>!fullSportsCatalog.map((e)=>_cleanSportLabel(e.sport).toLowerCase()).contains(x.toLowerCase()))) InputChip(label:Text(x),onDeleted:()=>_toggleInterest(x,false))]),
          ],
          const SizedBox(height:12),
          Row(children:[Expanded(child:TextField(controller:interestInput,textInputAction:TextInputAction.done,onSubmitted:(_)=>_addCustomInterest(),decoration:const InputDecoration(labelText:'Özel ilgi alanı',hintText:'Örn. Snooker, Sim Racing…',prefixIcon:Icon(Icons.add_circle_outline_rounded)))),const SizedBox(width:8),FilledButton.tonal(onPressed:_addCustomInterest,child:const Text('Ekle'))]),
        ])),
        const SizedBox(height:14),
        ModernCard(child:Row(children:[
          Container(width:48,height:48,decoration:BoxDecoration(color:scheme.primary.withValues(alpha:.12),borderRadius:BorderRadius.circular(15)),child:Icon(Icons.star_rounded,color:scheme.primary)),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Favori Takımlarım',style:TextStyle(fontWeight:FontWeight.w900)),
            Text(profile.favoriteTeams.isEmpty?'Henüz takım seçmedin. Canlı maç filtresi ve bildirimler için takım ekle.':'${profile.favoriteTeams.length} takım seçili • maçlar ve bildirimlerle eşleşir.',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12)),
          ])),
          const SizedBox(width:8),
          FilledButton.tonalIcon(onPressed:()=>c.push('/favorites'),icon:const Icon(Icons.add_rounded),label:Text(profile.favoriteTeams.isEmpty?'Takım ekle':'Yönet')),
        ])),
        const SizedBox(height:14),ModernCard(child:Row(children:[Container(width:48,height:48,decoration:BoxDecoration(color:scheme.primary.withValues(alpha:.12),borderRadius:BorderRadius.circular(15)),child:Icon(Icons.auto_awesome_rounded,color:scheme.primary)),const SizedBox(width:12),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Profil Stüdyosu',style:TextStyle(fontWeight:FontWeight.w900)),Text('Tema, çerçeve ve profil atmosferini ayrıca özelleştirebilirsin.',style:TextStyle(color:Colors.grey,fontSize:12))]))])),
        const SizedBox(height:18),ModernButton(label:saving?'Kaydediliyor...':'Değişiklikleri Kaydet',icon:Icons.check_circle_rounded,variant:ModernButtonVariant.gradient,expanded:true,loading:saving,onPressed:saving?null:save),const SizedBox(height:24)
      ])))));
  }

  Future<void> pick(bool isCover) async {
    try {
      final selected = await ProfileImageEditor.pickAndCrop(
        context,
        cover: isCover,
      );
      if (selected == null || !mounted) return;
      setState(() => saving = true);
      final url = await ref
          .read(profileRepositoryProvider)
          .uploadProfileImage(
            bytes: selected.bytes,
            extension: selected.extension,
            cover: isCover,
          );
      setState(() {
        if (isCover) {
          cover = url;
        } else {
          avatar = url;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Görsel yüklenemedi. Kamera/galeri iznini kontrol edip tekrar deneyebilirsin.')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> save() async {
    if (!key.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final p = ref.read(userProfileProvider);
      final un = AuthValidators.normalizeUsername(username.text);
      if (!await ref
          .read(profileRepositoryProvider)
          .isUsernameAvailable(un, excludeUserId: p.id)) {
        throw Exception('Bu kullanıcı adı zaten kullanılıyor.');
      }
      await ref
          .read(userProfileProvider.notifier)
          .saveProfile(
            displayName: name.text.trim(),
            username: un,
            teams: p.favoriteTeams,
            leagues: p.favoriteLeagues,
            interests: interests,
            bio: bio.text.trim(),
            avatarUrl: avatar,
            coverUrl: cover,
          );
      await ref.read(userProfileProvider.notifier).load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profil güncellendi.')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
