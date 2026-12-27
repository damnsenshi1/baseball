import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/feed_providers.dart';
import '../../shared/models/sport_category.dart';

class SportFilterBar extends ConsumerWidget {
  const SportFilterBar({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sport=ref.watch(selectedSportProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14,8,14,10),
      child: LayoutBuilder(builder:(context,b){
        // Masaüstünde 20+ chip satırı yerine tek, temiz seçim menüsü.
        if(b.maxWidth>=620){
          return Row(children:[
            const Icon(Icons.tune_rounded,size:19),const SizedBox(width:9),
            const Text('Akış konusu',style:TextStyle(fontWeight:FontWeight.w800)),
            const Spacer(),
            SizedBox(width:260,child:DropdownButtonFormField<SportCategory>(
              initialValue:sport,isExpanded:true,
              decoration:const InputDecoration(isDense:true,prefixIcon:Icon(Icons.sports_rounded),contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:10)),
              items:[for(final item in SportCategory.values) DropdownMenuItem(value:item,child:Text(item.title,maxLines:1,overflow:TextOverflow.ellipsis))],
              onChanged:(v){if(v!=null)ref.read(selectedSportProvider.notifier).state=v;},
            )),
          ]);
        }
        return SizedBox(height:44,child:ListView.separated(scrollDirection:Axis.horizontal,itemCount:SportCategory.values.length,separatorBuilder:(_,__)=>const SizedBox(width:6),itemBuilder:(_,i){final item=SportCategory.values[i];return ChoiceChip(label:Text(item.title,maxLines:1),selected:item==sport,onSelected:(_)=>ref.read(selectedSportProvider.notifier).state=item); }));
      }),
    );
  }
}
