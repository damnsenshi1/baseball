-- Yeni kullanıcı tetikleyicileri ve canlı yayın tabloları
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
CREATE TRIGGER on_auth_user_created_baseball AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_baseball_user();
CREATE TRIGGER trg_award_founding_fan AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.award_founding_fan();
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.app_releases;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.comments;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.community_messages;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.direct_messages;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.follow_requests;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.follows;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.moderation_panel_tombstones;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.notifications;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.post_likes;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.post_reposts;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.reports;
ALTER PUBLICATION supabase_realtime ADD TABLE ONLY public.support_tickets;
