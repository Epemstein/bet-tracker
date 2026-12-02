# Bet Tracker

Dashboard for bets placed across books, with partner splits. Live at https://epemstein.github.io/bet-tracker/

The page only shows data to people signed in through Supabase Auth; the key in `index.html` is Supabase's public (anon) key and can't read bets on its own. `setup.sql` creates the tables and access rules.
