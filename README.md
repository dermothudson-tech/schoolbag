# SchoolBag

## Supabase setup

1. Set `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `VAPID_PUBLIC_KEY` at the top of the script in `index.html`. Use only the public Supabase key and public VAPID key in the browser.
2. Enable email confirmation in Supabase Auth and add the deployed app URL to the allowed redirect URLs. The app expects the existing SchoolBag class tables and storage bucket as well as the chat schema below.
3. Review and run `supabase-chat.sql` in the Supabase SQL editor. It creates the chat tables, profile trigger, row-level policies, thread-creation function, and Realtime publication. It assumes these table names are not already used by an incompatible schema; reconcile any existing tables, grants, or policies before applying it. Existing permissive policies can override the intended restrictions.
4. Serve the app over HTTPS (or localhost). Sign up, verify the email, and sign in. All authenticated users can search the profile names; restrict the profile policy and thread-creation function if users should only discover members of their own school.

Chat history is stored in the new `dm_*` tables; existing `class_chat` messages are not migrated. Push subscriptions are stored in `push_subscriptions`. Sending notifications requires a separate trusted server or Supabase Edge Function with the matching VAPID private key; it should send Web Push payloads with `title` and `body` only to intended thread participants. The service worker opens the chat tab when a notification is clicked.

For existing chat installations, review and rerun `supabase-chat.sql` before deploying the updated app. It adds `text` and `edited_at` to messages, backfills `text`, and configures sender-only update and delete policies. Existing permissive policies and grants must also be reviewed.

On startup, SchoolBag restores locally saved classes and also reads `class_members.user_id` when that column exists. The legacy class membership setup stores only display names, so it cannot identify account memberships across devices; linking memberships to user IDs requires a separate database setup. Existing classes saved on the device remain available.