# Little Wins

A calendar where each day gets scratched off, and each one can hold a message, photos or a voice memo.

Open `index.html` to try it straight away. Until step 1 is done, everything stays on that one device.

## 1. Turn on syncing (free Supabase account)

1. Create a project at https://supabase.com.
2. Open **SQL Editor**, paste in all of `setup.sql`, and press **Run**. It shows two codes: `your_code` and `her_code`. Save them somewhere private.
3. In the project settings, find the **Project URL** and the **publishable** key (older projects call it **anon**). Put both in `config.js`. Never use the secret / service_role key.

## 2. Put it on GitHub

1. Upload `index.html`, `config.js`, `setup.sql` and `README.md` to a repository.
2. Go to **Settings > Pages**, choose **Deploy from a branch**, pick `main` and `/ (root)`, and save.
3. After a minute or so the site is at `https://YOUR-NAME.github.io/YOUR-REPO/`.

## 3. Open it

- **You:** open the site and enter `your_code`. Fill in Settings, then tap any day to write its two notes: one that opens if the day is crossed off, and one that opens if it was hard. After a hard day, the first note waits and opens with the next day that is crossed off.
- **Them:** press **Copy their link** and send it privately. It opens the calendar on any tablet or PC, with the same data on each.

## The look

There are five themes, each with a day and a night version. Until someone picks Day or Night, it follows the device. The one you pick is what they see first; they can pick another on each device. To change colours or add a theme, edit `THEMES` near the top of the script in `index.html`.

## Surprise letters

There is a letter for 7, 30 and 100 days in total. To change or add milestones, edit `MILES` in the script in `index.html`.

## The journal

Each day has a page, and every written page is finished with a 1 to 10 rating. Pages are locked in the browser with a password the writer chooses, and only the locked version is stored. A page is readable by you only if they share it. A forgotten password cannot be recovered, so suggest **Save a copy** now and then.

If you set the database up before the journal was added, run `setup.sql` again. It keeps everything you have.

## Keeping it private

- Names, messages, photos and marked days are in the database, never in this repository.
- Do not commit either code, or the private link, to GitHub. Anyone with the link can open the calendar.
- Future notes stay sealed: the database will not hand one over until that day is marked.
