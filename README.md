# My card game: score app

Setup takes a computer and a free Supabase account (database and sign-in) and your GitHub account (hosting).
Menu names in their dashboards may shift a little over time.

## 1. Create the database

1. Go to https://supabase.com, sign up, and create a new project on the Free plan.
2. Open **SQL Editor**, paste in everything from `schema.sql`, and press **Run**.

## 2. Turn off email confirmation

In **Authentication**, open the **Email** sign-in provider and switch off **Confirm email**.

Supabase's built-in email only reaches people on your own Supabase team, so with this left on, your friends couldn't finish signing up.

## 3. Connect the app

1. In your project's API settings, copy the **Project URL** and the **publishable** key (older projects call it **anon**).
2. Open `config.js` in a text editor and paste both between the quotes.

Never paste the **secret** or **service_role** key. The other two are safe to be public.

## 4. Put it online with GitHub Pages

1. On GitHub, make a new **public** repository called `card-game`. Free GitHub accounts need it to be public for Pages.
2. Choose **uploading an existing file**, then drag in everything inside this folder (the contents, not the folder itself) and commit.
3. Go to **Settings > Pages**. Under **Build and deployment**, pick **Deploy from a branch**, then `main` and `/ (root)`, and save.
4. After a minute or two it's live at `https://YOUR-USERNAME.github.io/card-game/`.

To update the app later, upload the changed files to the same repository.

## 5. Check it works

1. Make an account on your new site and start a game.
2. Open the **Game** tab for the invite code.
3. Open the site on another phone, enter the code, and watch a bid show up.

## Good to know

- **Pausing:** Supabase pauses Free projects after about a week with little activity. Your data is kept. Open the Supabase dashboard and resume the project before game night.
- **Forgotten passwords:** there's no reset email. You can set a new password in the SQL Editor:

  ```sql
  update auth.users
  set encrypted_password = extensions.crypt('new-password', extensions.gen_salt('bf'))
  where email = 'friend@example.com';
  ```

- **No setup yet?** Open `index.html` in a browser. Scoring works, but games stay on that device and there are no accounts or codes.
