-- Tree Mapper: 表示名 (メールごとの名前)
--
-- 目的: 「最近の更新」で、誰が変更したかを名前で表示する。
--   * members に display_name 列を足す。名前は各自がアプリの設定画面で自分の分だけ設定する
--   * 名前が未設定の人は、メールの @ より前を表示する
--   * members は今までどおり API から直接は読めない。名前の一覧と設定は、次の関数だけを通す
--       list_member_names()      メンバー全員の (ユーザーID, 名前, 自分かどうか, 名前を設定済みか)。メールは返さない
--       set_my_display_name(...) 自分の名前だけを設定する (空にすると未設定に戻る)
--
-- 適用方法: Supabase ダッシュボードの SQL Editor に、このファイル全体を貼り付けて実行する。
--           20261112000000_init.sql を適用済みであること。何度実行しても安全。

alter table members add column if not exists display_name text
  check (display_name is null or char_length(display_name) between 1 and 20);

-- メンバー全員の名前。updated_by (auth.users の id) から名前を引くために使う。
-- security definer: members / auth.users はクライアントから読めないまま、この関数だけが読む。
-- メンバー以外が呼んでも、何も返さない。
create or replace function list_member_names()
returns table (user_id uuid, name text, is_me boolean, is_custom boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select u.id,
         coalesce(m.display_name, split_part(m.email, '@', 1)),
         u.id = auth.uid(),
         m.display_name is not null
  from public.members m
  join auth.users u on lower(u.email) = m.email
  where public.is_member();
$$;

-- 自分の名前を設定する。前後の空白 (全角含む) は取り除く。空なら未設定に戻す。20 文字まで。
create or replace function set_my_display_name(p_name text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := nullif(regexp_replace(coalesce(p_name, ''), '^[\s　]+|[\s　]+$', '', 'g'), '');
begin
  if not public.is_member() then
    raise exception 'not a member' using errcode = '42501';
  end if;
  if v_name is not null and char_length(v_name) > 20 then
    raise exception 'display name is too long (max 20)' using errcode = '22001';
  end if;
  update public.members
     set display_name = v_name
   where email = lower(coalesce(auth.jwt() ->> 'email', ''));
end;
$$;

revoke all on function list_member_names(), set_my_display_name(text) from public, anon;
grant execute on function list_member_names(), set_my_display_name(text) to authenticated;
