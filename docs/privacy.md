# Privacy

- The game picture, sound and buttons travel only between your PS5 and your Mac, over the internet too. They pass through no server.
- The microphone is off until you turn it on. If you talk by holding a key, it stays open between two presses while you play, but only silence goes
  out. Your voice goes only to your PS5, which passes it to the voice chat. ConsoleShift does not store it.
- At home ConsoleShift needs no PlayStation password. For **Online: PSN** you type it on Sony's own page, in a window of the app or in your browser. The
  app does not read or keep it, it gets a key for Remote Play from PSN.
- That key and the ones that open your PS5 are stored only on your Mac, readable only by you:
  `~/Library/Application Support/local.ps5-view/accounts.plist`. **Sign Out of PSN** deletes the key for PSN.
- At home the only request to the internet is the ID lookup: **Find by Nickname** opens psntools.com in the background and sends it the nickname
  you typed. You can skip it and [enter the ID by hand](getting-started.md#find-the-account-id-yourself).
- With **Online: PSN** the app talks to Sony's servers, and it asks public servers of Cloudflare, Google and Moonlight which address your Mac has on
  the internet. With **Online: Home Address** it talks only to your home, and **Find** asks one of those servers.
  [The whole list](../THIRD_PARTY.md#services).
- While you watch, the Mac also sends small echo requests to your router, to see on whose side a bad connection is. They stay in your home.
- There are no analytics and no update checks.
