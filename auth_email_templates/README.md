# BASEBALL Auth Mail Şablonları

Supabase Dashboard → Authentication → Email Templates alanında ilgili HTML'i yapıştır.

Gönderen adının gerçekten **BASEBALL** görünmesi için daha sonra ücretsiz SMTP (ör. ücretsiz kotası olan bir transactional mail sağlayıcısı) bağlanmalıdır. Supabase'in test SMTP'si kullanılırken gönderici alan adı BASEBALL'a ait görünmez; şablon/konu ise markalı olabilir.

Önerilen konular:
- Confirm signup: `BASEBALL • E-postanı doğrula`
- Reset password: `BASEBALL • Şifre yenileme`
- Change email: `BASEBALL • E-posta değişikliği`

SMS/telefon OTP bu sürümde zorunlu değildir; ücret çıkarmamak için Google + e-posta doğrulama ana akıştır.
