-- Sporcu bilgisi: yaptığı spor, mevkisi ve şehri. Hepsi isteğe bağlıdır.
alter table public.profiles
  add column if not exists main_sport text check (char_length(main_sport) <= 40),
  add column if not exists position text check (char_length(position) <= 40),
  add column if not exists city text check (char_length(city) <= 40);
