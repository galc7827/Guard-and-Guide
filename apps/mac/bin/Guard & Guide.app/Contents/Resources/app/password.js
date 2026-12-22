/*
 * QAC password checker for the QAC apps (see apps/shared/PASSWORD.md).
 *
 * Estimates how many guesses a password-guessing computer would need, the way attackers guess:
 * common passwords and well-known phrases first, then words and names, years, keyboard runs,
 * sequences and repeats, then everything else by brute force. Plain teaching aid, not a security
 * guarantee.
 * The times are for a criminal with a rig of modern graphics cards guessing against a website's
 * stolen password list that was stored with a fast scramble: about a trillion guesses a second.
 * That is the bad case, not the usual one; it is meant to be realistic, not to frighten.
 * Runs in Node (require), in a browser and in JavaScriptCore (global QacPasswordCheck).
 * The PowerShell copy (apps/windows/QacPassword.ps1) must give the same results; its word lists
 * come from apps/shared/password.json (node tools/export-password.js). Pure ASCII.
 * Nothing is kept: check() only returns what it found.
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.QacPasswordCheck = factory();
}(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  // ---- word lists, most used first (rank = place in the list) ------------------------------

  const COMMON = ('123456 password 123456789 12345678 12345 qwerty 1234567 111111 123123 abc123 1234567890 ' +
    'password1 iloveyou 1q2w3e4r 000000 qwerty123 zaq12wsx dragon sunshine princess letmein 654321 monkey ' +
    '1qaz2wsx 123321 qwertyuiop superman asdfghjkl 666666 121212 football baseball welcome admin login starwars ' +
    'master hello freedom whatever qazwsx trustno1 123qwe passw0rd shadow michael jennifer jordan hunter buster ' +
    'soccer harley batman andrew tigger charlie robert thomas hockey ranger daniel hannah maggie jessica pepper ' +
    'killer ashley joshua summer love nicole chelsea biteme matthew access yankees dallas austin thunder taylor ' +
    'matrix mustang cookie flower ginger purple chocolate angel lovely butterfly liverpool secret computer ' +
    'internet pokemon minecraft fortnite roblox naruto google apple samsung cheese banana orange snoopy family ' +
    'friends blink182 hello123 welcome1 admin123 password123 qwerty1 abc12345 1111 0000 1234 12341234 11111111 ' +
    '88888888 7777777 987654321 aa123456 qwe123 1qazxsw2 asdf asdf1234 zxcvbnm zxcvbn test test123 guest ' +
    'changeme default root user letmein1 iloveu loveme babygirl princess1 sunshine1 football1 monkey1 dragon1 ' +
    'master1 shadow1 superman1 batman1 spiderman starwars1 pokemon1 cookie1 chicken hotdog pizza unicorn rainbow ' +
    'kitty puppy doggy mommy daddy jesus heaven forever mybaby lovers sweety sweetie cupcake bubbles princesa ' +
    'qwerty12 qwertyu 1q2w3e 1q2w3e4r5t q1w2e3r4 a1b2c3 abcd1234 abcdef abc123456 password12 password! passwort ' +
    'iloveyou1 iloveyou2 123456a 123abc 112233 123654 159753 147258369 147258 159357 789456 456789 101010 ' +
    'qweasd qweasdzxc asdasd zxczxc aaaaaa 1234qwer qwer1234 mustang1 jordan23 michael1 charlie1 summer1 ' +
    'winter spring autumn hello1 secret1 freedom1 access14 starwars123 pokemon123 minecraft1 roblox123 ' +
    'fortnite1 letmein123 welcome123 admin1 administrator 123456789a 1234567a 12345a 12345q 1234561 ' +
    'pass pass123 pass1234 p@ssw0rd p@ssword passw0rd1 abc 123 qaz123 zaq123 1qaz 2wsx').split(' ');

  const WORDS = ('love life home family god baby happy lucky sweet angel star sun moon sky blue red green black ' +
    'white pink gold silver dog cat fish bird horse tiger lion bear wolf eagle dragon monkey bunny puppy kitten ' +
    'pony panda shark snake fox duck frog turtle dolphin unicorn rainbow flower rose lily daisy tree forest ' +
    'ocean sea beach river lake rain snow storm fire water earth wind summer winter spring autumn fall night ' +
    'day morning dream magic music dance song game play player win winner king queen prince princess knight ' +
    'hero super power ninja pirate wizard ghost monster robot rocket space planet world city town house car ' +
    'truck bike boat train plane jet ball soccer football baseball basketball hockey golf tennis team club ' +
    'school teacher friend friends best mom dad mother father sister brother son daughter grandma grandpa ' +
    'uncle aunt cousin wife husband girl boy man woman kid kids child people pizza cake cookie candy sugar ' +
    'honey apple banana cherry orange lemon peach berry grape mango coffee tea milk chocolate cheese bread ' +
    'butter pepper salt spice taco burger hotdog chicken bacon pasta rice soup salad corn bean pea potato ' +
    'tomato carrot onion garlic cream ice icecream jelly jam pie muffin cupcake donut pancake waffle popcorn ' +
    'chip chips fries juice soda water wine beer party birthday holiday christmas easter halloween friday ' +
    'monday sunday weekend january february march april may june july august september october november ' +
    'december time year today tomorrow forever always never one two three four five six seven eight nine ten ' +
    'first last big small little tiny huge tall short long fast slow hot cold cool warm new old young good bad ' +
    'nice pretty cute funny crazy silly smart wild free brave strong soft hard dark light bright shiny secret ' +
    'hidden lost found open close door window key lock box book page pen paper letter word name number code ' +
    'computer phone laptop internet email online video movie film show tv radio camera photo picture art color ' +
    'paint draw write read sing jump run walk swim fly climb ride drive cook bake eat drink sleep wake smile ' +
    'laugh cry hug kiss hope wish faith trust peace joy fun cool awesome amazing great super ultra mega epic ' +
    'master boss chief captain doctor nurse police fire army navy soldier warrior hunter farmer builder ' +
    'cowboy angel devil heaven hell spirit soul heart mind body hand foot eye eyes face hair head blood bone ' +
    'skull rock stone metal iron steel diamond crystal pearl ruby jade gem money cash coin dollar rich gold ' +
    'happy sad angry hungry tired sleepy lazy busy ready steady thunder lightning cloud sunny shadow sunset ' +
    'sunrise sunshine moonlight starlight midnight noon garden flowerpot grass leaf leaves wood park mountain ' +
    'hill valley desert island jungle cave castle tower bridge road street circle square corner center north ' +
    'south east west left right up down top bottom inside outside over under above below around back front ' +
    'hello goodbye welcome thanks please sorry yes okay maybe nothing something everything anything nobody ' +
    'somebody everybody always sometimes chicago boston texas london paris tokyo canada america usa england ' +
    'ireland scotland mexico china japan india africa europe asia australia florida california york jersey ' +
    'purple yellow brown grey gray orange violet indigo silver bronze copper ' +
    'tiger lion leopard cheetah zebra giraffe elephant hippo rhino gorilla koala kangaroo penguin owl hawk ' +
    'falcon raven crow parrot chicken rooster goat sheep lamb cow pig piggy mouse rat hamster rabbit squirrel ' +
    'deer moose bison buffalo camel llama alpaca donkey mule octopus whale seal otter beaver badger lizard ' +
    'gecko spider bee bug butterfly ant worm snail crab lobster shrimp salmon trout ' +
    'guitar piano drum drums violin flute trumpet band rockstar rap jazz pop disco ballet ' +
    'pencil crayon marker eraser ruler glue scissors backpack lunch recess homework math science history ' +
    'spelling reading class grade student ' +
    'kitchen bedroom bathroom garage yard fence gate roof floor wall table chair bed couch sofa lamp clock ' +
    'mirror blanket pillow toy toys doll teddy lego puzzle kite balloon bubble bubbles sticker slime ' +
    'batman superman spiderman ironman hulk thor yoda jedi sith vader pikachu mario luigi zelda sonic kirby ' +
    'elsa anna olaf simba nemo dory woody buzz shrek minion minions barbie ' +
    'jesus christ lord bible church grace blessed bless glory holy saint ' +
    'turtle bake bakes baking pizzas hat cap shoe shoes sock socks shirt dress coat boot boots glove ' +
    'banana bread toast egg eggs ham steak sushi noodle noodles').split(' ');

  const NAMES = ('max bella charlie lucy cooper luna buddy daisy rocky molly bailey sadie coco lola ' +
    'oscar milo bear duke tucker jack toby maggie sophie chloe stella zoe lily roxy penny ruby rosie gizmo ' +
    'oreo pepper ginger shadow smokey tigger simba nala oliver leo loki thor zeus apollo ' +
    'fluffy snowball muffin peanut biscuit cookie whiskers mittens socks boots patches sparky rusty ' +
    'scooter bandit buster bruno rex spot fido ' +
    'james john robert michael william david richard joseph thomas charles chris christopher daniel matthew ' +
    'anthony mark donald steven paul andrew joshua kenneth kevin brian george timothy ronald jason edward ' +
    'jeffrey ryan jacob gary nicholas eric jonathan stephen larry justin scott brandon benjamin samuel ' +
    'gregory alexander patrick frank raymond jack dennis jerry tyler aaron jose adam nathan henry peter ' +
    'zachary douglas harold kyle noah ethan liam mason logan lucas aiden elijah owen caleb dylan luke ' +
    'mary patricia jennifer linda elizabeth barbara susan jessica sarah karen lisa nancy betty margaret ' +
    'sandra ashley kimberly emily donna michelle carol amanda dorothy melissa deborah stephanie rebecca ' +
    'sharon laura cynthia kathleen amy angela shirley anna brenda pamela emma nicole helen samantha ' +
    'katherine christine debra rachel carolyn janet catherine maria heather diane ruth julie olivia ' +
    'joyce virginia victoria kelly lauren christina joan evelyn judith megan andrea cheryl hannah jacqueline ' +
    'martha gloria teresa ann sara madison frances kathryn janice jean abigail alice judy sophia grace ' +
    'denise amber doris marilyn danielle beverly isabella theresa diana natalie brittany charlotte marie ' +
    'kayla alexis lori ava mia harper ella avery scarlett aria chloe layla riley nora zoey hazel aurora ' +
    'pat smith jones brown wilson taylor johnson williams miller davis garcia anderson').split(' ');

  // Sayings, quotes and titles many people know, letters only: capitals, spaces and symbols in
  // between do not hide them.
  const PHRASES = ('tobeornottobe tobeornottobethatisthequestion maytheforcebewithyou maythethbewithyou ' +
    'thelordismyshepherd ourfatherwhoartinheaven inthebeginning godblessamerica ingodwetrust jesuslovesme ' +
    'amazinggrace thereisnoplacelikehome theresnoplacelikehome homesweethome keepcalmandcarryon ' +
    'correcthorsebatterystaple thequickbrownfox thequickbrownfoxjumpsoverthelazydog onceuponatime ' +
    'happilyeverafter onetwothree onetwothreefour onetwothreefourfive onetwothreefourfivesix ' +
    'onetwothreefourfivesixseven onetwothreefourfivesixseveneight onetwothreefourfivesixseveneightnineten ' +
    'iloveyousomuch iloveyouforever iloveyoumom iloveyoudad iloveyoubaby iloveyoutothemoonandback ' +
    'ilovemydog ilovemycat ilovemykids ilovemywife ilovemyhusband ilovemyfamily ilovemymom ilovemylife ' +
    'livelaughlove liveandletlive loveconquersall allyouneedislove makelovenotwar peaceandlove peaceonearth ' +
    'happybirthday happybirthdaytoyou merrychristmas happynewyear trickortreat goodmorning goodnight ' +
    'sweetdreams practicemakesperfect betterlatethannever actionsspeaklouderthanwords honestyisthebestpolicy ' +
    'anappleaday anappleadaykeepsthedoctoraway theearlybirdcatchestheworm theearlybirdgetstheworm ' +
    'lookbeforeyouleap easycomeeasygo nopainnogain timeismoney knowledgeispower thetimeisnow ' +
    'wherethereisawillthereisaway wheretheresawilltheresaway everythinghappensforareason onedayatatime ' +
    'thistooshallpass neversaynever nevergiveup followyourdreams followyourheart believeinyourself ' +
    'dreamscometrue lifeisgood lifeisbeautiful lifeislikeaboxofchocolates youonlyliveonce seizetheday ' +
    'carpediem hakunamatata abracadabra opensesame supercalifragilisticexpialidocious dontworrybehappy ' +
    'whatdoesntkillyoumakesyoustronger iamyourfather tobecontinued houstonwehaveaproblem youshallnotpass ' +
    'winteriscoming elementarymydearwatson lightscameraaction showmethemoney toinfinityandbeyond ' +
    'livelongandprosper beammeupscotty resistanceisfutile etphonehome callmeishmael itwasthebestoftimes ' +
    'ithinkthereforeiam ihaveadream wethepeople fourscoreandsevenyearsago romeoandjuliet aliceinwonderland ' +
    'overtherainbow somewhereovertherainbow harrypotter lordoftherings gameofthrones hockeynightincanada ' +
    'twinkletwinklelittlestar maryhadalittlelamb rowrowrowyourboat humptydumpty jackandjill ' +
    'ocanadaourhomeandnativeland thetruenorthstrongandfree thisismypassword mypasswordis iforgotmypassword ' +
    'letmeinplease whatisthepassword whatsthepassword strongpassword jemesouviens lavieestbelle ' +
    'jetaimebeaucoup jetaimeplusquetout liberteegalitefraternite jepensedoncjesuis etreounepasetre ' +
    'iletaitunefois bonneannee joyeuxnoel bonanniversaire monmotdepasse').split(' ');

  // The plain letter for each accented one, U+00C0 to U+017F (a dot: none).
  const FOLD = 'aaaaaaaceeeeiiiidnooooo.ouuuuyts' + 'aaaaaaaceeeeiiiidnooooo.ouuuuyty' +
    'aaaaaaccccccccddddeeeeeeeeeegggggggghhhhiiiiiiiiiiiijjkkkllllllllllnnnnnnnnnoooooooorrrrrrssssssss' +
    'ttttttuuuuuuuuuuuuwwyyyzzzzzzs';

  const LETTERS_RE = /^[a-z]+$/;
  const MAX_SCAN = 64;         // only the first 64 characters are looked at (the boxes take no more)
  const MAX_WORD = 16;
  const L2 = Math.log10(2);
  const RATE_LOG = 12;         // a trillion guesses a second
  // Levels by guess time: under a second, a day, a year, 100 years, then more.
  const LEVEL_AT = [12, 16.94, 19.5, 21.5];
  const LABELS = ['Very weak', 'Weak', 'Fair', 'Strong', 'Very strong'];
  const COLORS = ['red', 'orange', 'yellow', 'green', 'teal'];
  const UNLEET = Object.assign(Object.create(null), { '@': 'a', '4': 'a', '3': 'e', '1': 'i', '!': 'i', '0': 'o', '$': 's', '5': 's', '7': 't', '+': 't' });
  // The keyboard's rows, then its columns, also shifted (!QAZ) and without the number (qazwsx).
  const ROWS = ['1234567890-=', '!@#$%^&*()_+', 'qwertyuiop[]\\', 'asdfghjkl;\'', 'zxcvbnm,./',
    '1qaz', '2wsx', '3edc', '4rfv', '5tgb', '6yhn', '7ujm',
    '!qaz', '@wsx', '#edc', '$rfv', '%tgb', '^yhn', '&ujm',
    'qaz', 'wsx', 'edc', 'rfv', 'tgb', 'yhn', 'ujm'];
  const VOWELS = 'aeiouy';

  // Rounded so that this file and the PowerShell copy add up exactly the same numbers.
  function r6(x) { return Math.floor(x * 1e6 + 0.5) / 1e6; }
  function r2(x) { return Math.floor(x * 100 + 0.5) / 100; }

  // word -> { log, common }: the guesses (log10) to reach it in an attacker's list.
  const DICT = (function () {
    const d = Object.create(null);
    COMMON.forEach((w, i) => { if (w && !d[w]) d[w] = { log: r6(Math.log10(i + 1)), common: true }; });
    [WORDS, NAMES].forEach((list) => list.forEach((w, i) => {
      if (!w) return;
      const log = r6(Math.log10(1000 + 20 * (i + 1)));
      if (!d[w] || (!d[w].common && log < d[w].log)) d[w] = { log, common: false };
    }));
    return d;
  }());

  // The small, plain letter: A and a with an accent are both a.
  function plainChar(ch) {
    const c = ch.charCodeAt(0);
    if (c >= 65 && c <= 90) return String.fromCharCode(c + 32);
    const f = FOLD[c - 0xC0];
    return f && f !== '.' ? f : ch;
  }
  function kindOf(ch) {
    const c = ch.charCodeAt(0);
    if (c >= 97 && c <= 122) return 'lower';
    if (c >= 65 && c <= 90) return 'upper';
    if (c >= 48 && c <= 57) return 'digit';
    if (c >= 32 && c <= 126) return 'symbol';
    return 'other';
  }
  const SIZE = { lower: 26, upper: 26, digit: 10, symbol: 33, other: 100 };

  // Extra guesses for capital letters in a word: none, the first or all (x2), or mixed.
  function caseLog(piece) {
    let up = 0; let low = 0;
    for (let k = 0; k < piece.length; k++) { const t = kindOf(piece[k]); if (t === 'upper') up++; else if (t === 'lower') low++; }
    if (up === 0) return 0;
    if (low === 0 || (up === 1 && kindOf(piece[0]) === 'upper')) return L2;
    return L2 * (1 + Math.min(up, 5));
  }

  // A letter of another alphabet (Greek, Cyrillic, Arabic, Korean...).
  function isForeign(c) { return (c >= 0x180 && c < 0x2000) || (c >= 0x3040 && c < 0xD800); }

  function wordLike(w) {
    if (!LETTERS_RE.test(w)) return false;
    let v = 0; let run = 0;
    for (let k = 0; k < w.length; k++) {
      if (VOWELS.indexOf(w[k]) >= 0) { v++; run = 0; } else { run++; if (run >= 4) return false; }
    }
    return v >= 1 && v * 4 >= w.length;
  }

  // Every guessable piece: { i, j (end, not included), log, kind }, in a fixed order.
  function findMatches(pw, lower, unleet) {
    const out = [];
    const n = Math.min(pw.length, MAX_SCAN);
    // Words and common passwords, also with letters swapped for look-alikes (p@ssw0rd).
    for (let i = 0; i < n; i++) {
      for (let j = i + 3; j <= Math.min(n, i + MAX_WORD); j++) {
        const piece = pw.slice(i, j);
        const plain = lower.slice(i, j);
        const hit = DICT[plain];
        if (hit) out.push({ i, j, log: r6(hit.log + caseLog(piece)), kind: hit.common ? 'common' : 'word' });
        const un = unleet.slice(i, j);
        if (un !== plain && DICT[un]) {
          let subs = 0;
          for (let k = 0; k < un.length; k++) if (un[k] !== plain[k]) subs++;
          const h = DICT[un];
          out.push({ i, j, log: r6(h.log + caseLog(piece) + L2 * Math.min(subs, 4)), kind: h.common ? 'common' : 'word' });
        }
      }
    }
    // Well-known phrases, by their letters alone (To be, or not to be).
    let letters = ''; const at = [];
    for (let k = 0; k < n; k++) if (LETTERS_RE.test(lower[k])) { letters += lower[k]; at.push(k); }
    PHRASES.forEach((p) => {
      const k = letters.indexOf(p);
      if (k >= 0) out.push({ i: at[k], j: at[k + p.length - 1] + 1, log: 5, kind: 'phrase' });
    });
    // Years, 1900 to 2039.
    for (let i = 0; i + 4 <= n; i++) {
      const y = lower.slice(i, i + 4);
      if (/^(19[0-9][0-9]|20[0-3][0-9])$/.test(y)) out.push({ i, j: i + 4, log: r6(Math.log10(140)), kind: 'year' });
    }
    // Letters or numbers in order: abc, 4321.
    for (let i = 0; i + 3 <= n; i++) {
      const c0 = lower.charCodeAt(i);
      const isD = (c) => c >= 48 && c <= 57;
      const isL = (c) => c >= 97 && c <= 122;
      if (!isD(c0) && !isL(c0)) continue;
      const d = lower.charCodeAt(i + 1) - c0;
      if (d !== 1 && d !== -1) continue;
      let end = i + 1;
      while (end < n) {
        const c = lower.charCodeAt(end);
        if ((isD(c0) ? isD(c) : isL(c)) && c - lower.charCodeAt(end - 1) === d) end++;
        else break;
      }
      const base = 'az019'.indexOf(lower[i]) >= 0 ? 4 : isD(c0) ? 10 : 26;
      for (let j = i + 3; j <= end; j++) out.push({ i, j, log: r6(Math.log10(base * (j - i) * (d < 0 ? 2 : 1))), kind: 'sequence' });
    }
    // Keys next to each other on the keyboard: qwer, asdf, !@#$, 1qaz.
    for (let i = 0; i + 3 <= n; i++) {
      ROWS.forEach((row) => {
        const p = row.indexOf(lower[i]);
        if (p < 0) return;
        [1, -1].forEach((dir) => {
          let len = 1;
          while (i + len < n && p + len * dir >= 0 && p + len * dir < row.length && lower[i + len] === row[p + len * dir]) len++;
          for (let k = Math.min(4, row.length); k <= len; k++) out.push({ i, j: i + k, log: r6(Math.log10(40 * k)), kind: 'keyboard' });
        });
      });
    }
    // The same character again and again: aaaa, 1111.
    for (let i = 0; i + 3 <= n; i++) {
      if (i > 0 && lower[i - 1] === lower[i]) continue;
      let end = i + 1;
      while (end < n && lower[end] === lower[i]) end++;
      for (let j = i + 3; j <= end; j++) out.push({ i, j, log: r6(Math.log10(SIZE[kindOf(lower[i])] * (j - i))), kind: 'repeat' });
    }
    // A piece repeated: abab, 123123, a password typed twice. The first copy costs what it is made
    // of, the ones after it only how many there are; the last may lack the space or symbol between
    // them (maple-maple). Counted from where the repeating starts; a piece that is itself a repeat
    // (one character over and over, abab) is not counted again.
    for (let u = 2; 2 * u - 1 <= n; u++) {
      for (let i = 0; i + 2 * u - 1 <= n; i++) {
        let end = i + u;
        while (end < n && lower[end] === lower[end - u]) end++;
        const cut = u > 3 && (end - i) % u === u - 1 && kindOf(lower[i + u - 1]) === 'symbol';
        if (end < i + 2 * u && !cut) continue;
        const unit = lower.slice(i, i + u);
        if ((i >= u && lower.slice(i - u, i) === unit) || (unit + unit).indexOf(unit, 1) < u) continue;
        for (let j = i + 2 * u; j <= end; j += u) out.push({ i: i + u, j, log: r6(Math.log10((j - i) / u)), kind: 'repeat' });
        if (cut) out.push({ i: i + u, j: end, log: r6(Math.log10((end - i + 1) / u)), kind: 'repeat' });
      }
    }
    // Something that reads like a word or a name, even if it is not on the lists.
    for (let i = 0; i < n; i++) {
      for (let j = i + 4; j <= Math.min(n, i + 10); j++) {
        const w = unleet.slice(i, j);
        const plain = lower.slice(i, j);
        // Letters, and digits standing in for letters (tr0ub4dor); it starts and ends with a letter.
        if (!wordLike(w) || !LETTERS_RE.test(lower[i]) || !LETTERS_RE.test(lower[j - 1]) || !/^[a-z0-9]+$/.test(plain)) continue;
        let subs = 0;
        for (let k = 0; k < w.length; k++) if (w[k] !== plain[k]) subs++;
        if (subs * 2 > w.length) continue;
        const len = j - i;
        out.push({ i, j, log: r6(Math.min(len * Math.log10(26), 3.2 + len / 3) + caseLog(pw.slice(i, j)) + L2 * Math.min(subs, 4)), kind: 'wordlike' });
      }
    }
    // A word or a name in another alphabet: no list here has it, so it is priced by its length.
    for (let i = 0; i < n; i++) {
      for (let j = i + 1; j <= Math.min(n, i + 10) && isForeign(pw.charCodeAt(j - 1)); j++) {
        if (j - i >= 3) out.push({ i, j, log: r6(3.2 + (j - i) / 3), kind: 'wordlike' });
      }
    }
    // A short word that is not on the lists (a, to, the), on its own between spaces, hyphens,
    // underscores or dots: there are few.
    for (let i = 0; i < n; i++) {
      let j = i;
      while (j < n && j - i < 4 && LETTERS_RE.test(lower[j])) j++;
      const w = lower.slice(i, j);
      const sep = i > 0 ? pw[i - 1] : pw[j];
      if (j - i > 3 || !wordLike(w) || DICT[w] || !sep || ' -_.'.indexOf(sep) < 0) continue;
      if ((j < n && pw[j] !== sep) || pw.indexOf(sep) === pw.lastIndexOf(sep)) continue;
      out.push({ i, j, log: r6(j - i + caseLog(pw.slice(i, j))), kind: j - i < 3 ? 'short' : 'word' });
    }
    // The same space or symbol again between words (maple-rocket-whisper): once the first is
    // known, the rest are guessed with it.
    const seenSep = Object.create(null);
    for (let i = 0; i < n; i++) {
      const t = kindOf(lower[i]);
      if ((t !== 'symbol' && t !== 'other') || isForeign(pw.charCodeAt(i))) continue;
      if (seenSep[pw[i]]) out.push({ i, j: i + 1, log: r6(L2), kind: 'separator' });
      seenSep[pw[i]] = true;
    }
    return out;
  }

  const FOUND_TEXT = {
    common: 'a very common password', phrase: 'a well-known phrase', word: 'a common word or name', wordlike: 'a word or name',
    year: 'a year', sequence: 'letters or numbers in order', keyboard: 'keys next to each other on the keyboard',
    repeat: 'the same thing repeated'
  };
  const FOUND_MANY = { word: 'common words or names', wordlike: 'words or names' };
  const PATTERNS = { year: true, sequence: true, keyboard: true, repeat: true };

  function crackText(secLog) {
    if (secLog < 0) return 'Instantly';
    const s = Math.pow(10, secLog);
    const about = (v, unit) => { const k = Math.max(1, Math.floor(v + 0.5)); return 'About ' + k + ' ' + unit + (k === 1 ? '' : 's'); };
    if (s < 60) return about(s, 'second');
    if (s < 3600) return about(s / 60, 'minute');
    if (s < 86400) return about(s / 3600, 'hour');
    if (s < 2629800) return about(s / 86400, 'day');
    if (s < 31557600) return about(s / 2629800, 'month');
    const y = s / 31557600;
    if (y < 100) return about(y, 'year');
    // Beyond that a number means little: computers get faster every year.
    return 'Over 100 years';
  }
  function compareText(secLog) {
    if (secLog < 0) return 'Guessing software would find it almost at once.';
    const s = Math.pow(10, secLog);
    if (s < 3600) return 'Guessing software would find it in under an hour.';
    if (s < 86400) return 'Guessing software would find it within a day.';
    const y = s / 31557600;
    if (y < 1) return 'Guessing software would find it within a year.';
    if (y < 100) return 'Guessing software would need years to find it.';
    return 'Very hard to guess, even for criminals with powerful computers.';
  }

  function check(text) {
    const pw = (typeof text === 'string' ? text : '').slice(0, MAX_SCAN);
    const n = pw.length;
    if (!n) {
      return { empty: true, length: 0, classes: { lower: false, upper: false, digit: false, symbol: false, other: false }, bricks: [],
        log10: 0, level: -1, label: '', color: '', crack: '', compare: '', checks: [], found: [], tip: 'Type a password to see how strong it is.' };
    }
    const classes = { lower: false, upper: false, digit: false, symbol: false, other: false };
    let lower = ''; let unleet = '';
    for (let k = 0; k < n; k++) {
      classes[kindOf(pw[k])] = true;
      const l = plainChar(pw[k]);
      lower += l;
      unleet += UNLEET[l] || l;
    }
    let card = 0;
    Object.keys(SIZE).forEach((t) => { if (classes[t]) card += SIZE[t]; });
    const bf = r6(Math.log10(card));
    const matches = findMatches(pw, lower, unleet);
    const byEnd = [];
    for (let j = 0; j <= n; j++) byEnd.push([]);
    matches.forEach((m) => byEnd[m.j].push(m));
    // Fewest guesses to reach each position: brute force one character, or end a piece here.
    const best = [0]; const back = [null];
    for (let j = 1; j <= n; j++) {
      best[j] = r6(best[j - 1] + bf); back[j] = null;
      byEnd[j].forEach((m) => { const c = r6(best[m.i] + m.log); if (c < best[j]) { best[j] = c; back[j] = m; } });
    }
    const path = [];
    for (let j = n; j > 0;) { const m = back[j]; if (m) { path.unshift(m); j = m.i; } else j--; }
    const weak = [];
    for (let k = 0; k < n; k++) weak.push(false);
    // The common passwords and phrases that, with all their copies, are at least half of it.
    const known = matches.filter((m) => (m.kind === 'common' || m.kind === 'phrase') &&
      (lower.split(lower.slice(m.i, m.j)).length - 1) * (m.j - m.i) * 2 >= n);
    // What was found, for people: a common password that is only a small part of it is just a
    // common word, and words that follow each other are named together.
    const log10 = r2(Math.max(0, best[n]));
    let level = 0;
    while (level < 4 && log10 >= LEVEL_AT[level]) level++;
    // In a strong password, words are just what it is made of (a passphrase): not flagged.
    const parts = []; let words = 0;
    path.forEach((m) => {
      if (m.kind === 'separator' || m.kind === 'short') return;
      const kind = m.kind === 'common' && known.indexOf(m) < 0 && LETTERS_RE.test(lower.slice(m.i, m.j)) ? 'word' : m.kind;
      if (level >= 3 && (kind === 'word' || kind === 'wordlike')) return;
      for (let k = m.i; k < m.j; k++) weak[k] = true;
      if (kind === 'word') words++;
      const last = parts.length ? parts[parts.length - 1] : null;
      if (last && last.j === m.i && last.kind === kind && FOUND_MANY[kind]) { last.j = m.j; last.many = true; }
      else parts.push({ i: m.i, j: m.j, kind, many: false });
    });
    const found = []; const seen = Object.create(null);
    parts.forEach((p) => {
      const text = p.many ? FOUND_MANY[p.kind] : FOUND_TEXT[p.kind];
      const shown = text + ' ("' + pw.slice(p.i, p.j) + '")';
      if (seen[shown]) return;
      seen[shown] = true;
      found.push({ kind: p.kind, shown, hidden: text });
    });
    const secLog = log10 - RATE_LOG;
    const kinds = Object.keys(classes).filter((t) => classes[t]).length;
    // Judged from every piece, not only the cheapest ones: 123456 is a common password and a pattern.
    const isListed = known.some((m) => m.kind === 'common' && m.j - m.i === n);
    const isPhrase = !known.some((m) => m.kind === 'common');
    const built = isPhrase ? 'It is built on a phrase many people know.' : 'It is built on one of the passwords people use most.';
    // A pattern inside a common password counts too (hello123), but not a chance one in a word (banana).
    const commons = known.concat(path).filter((m) => m.kind === 'common');
    const hasPattern = found.some((f) => PATTERNS[f.kind]) || matches.some((m) => PATTERNS[m.kind] &&
      commons.some((c) => c.i <= m.i && m.j <= c.j && (!LETTERS_RE.test(lower.slice(m.i, m.j)) || (m.j - m.i) * 2 >= c.j - c.i)));
    const checks = [
      { id: 'length', ok: n >= 12, title: '12 characters or more',
        detail: n >= 12 ? n + ' characters. A good length.' : n + (n === 1 ? ' character' : ' characters') + '. Add ' + (12 - n) + ' more.' },
      { id: 'common', ok: !known.length, title: 'Not a common password',
        detail: !known.length ? 'It is not on the lists of passwords people use most.'
          : isListed ? 'It is one of the passwords people use most, so it is guessed first.' : built },
      { id: 'pattern', ok: !hasPattern, title: 'No easy patterns',
        detail: hasPattern ? 'Patterns like 1234, qwerty, aaa or a year are guessed early.' : 'No 1234, qwerty, repeated letters or years.' },
      // A long passphrase needs no mix: its length already makes it hard to guess.
      { id: 'mix', ok: kinds >= 3 || n >= 16, title: 'A mix of characters, or extra length',
        detail: kinds >= 3 ? 'A good mix.' : (n >= 16 ? 'Long enough that a mix is not needed.' : 'Capitals, numbers or symbols help a little. Length helps more.') }
    ];
    let tip;
    if (isListed) tip = 'This is one of the most used passwords. Choose something nobody else would.';
    else if (known.length && level < 3) tip = built + (isPhrase ? ' Choose words that do not belong together.' : ' Choose something nobody else would.');
    else if (n < 8) tip = 'Make it longer. Aim for 12 characters or more.';
    else if (hasPattern && level < 3) tip = 'Avoid patterns like 1234, qwerty, aaa or a year. They are guessed first.';
    else if (n < 12) tip = 'Make it longer: add another word.';
    else if (level < 3 && words > 1) tip = 'These are very common words. Add one or two less common ones.';
    else if (level < 3) tip = 'Add another word, or put a number or symbol somewhere unexpected.';
    else if (level === 3) tip = 'Strong. One more word would make it very strong.';
    else tip = 'Very strong. Use it for one account only, let a password manager remember it, and turn on 2-step verification.';
    if (level >= 2 && examples.some((e) => e.text === pw)) tip = 'This is an example from this page, so do not use it. Make up your own the same way.';
    return {
      empty: false, length: n, classes,
      bricks: weak.map((w, k) => ({ kind: kindOf(pw[k]), weak: w })),
      log10, level, label: LABELS[level], color: COLORS[level],
      crack: crackText(secLog), compare: compareText(secLog), checks, found, tip
    };
  }

  const lessons = [
    { id: 'long', title: 'Length matters most', text: 'Each extra character multiplies the guesses needed. Aim for at least 12. Swapping o for 0 adds very little.' },
    { id: 'phrase', title: 'Use a passphrase', text: 'Five or more unrelated words, such as maple-rocket-whisper-canyon-tulip (not that one), are long, easy to remember and hard to guess. Do not use a saying, a quote or a song.' },
    { id: 'unique', title: 'A different password for each account', text: 'Many passwords are stolen, not guessed: leaked by a website or typed into a fake sign-in page, then tried on other sites. A different password for each account keeps the damage to one.' },
    { id: 'manager', title: 'Use a password manager', text: 'The one built into your phone or web browser can create and remember a strong password for every account.' },
    { id: 'secret', title: 'Never share it', text: 'Banks and other companies never ask for your password by email, text or phone. Anyone who does is trying to steal it.' },
    { id: 'personal', title: 'Avoid personal details', text: 'Names, birthdays, pets and favourite teams are easy to find on social media.' }
  ];
  // The one step that protects an account even when its password is stolen: shown on its own card,
  // after the result and before the examples (apps/shared/PASSWORD.md).
  const mfa = {
    title: 'Turn on 2-step verification wherever you can',
    text: 'Even a very strong password can be stolen, by a fake sign-in page or a website\'s data leak. 2-step verification, also called multi-factor authentication (MFA), means signing in also needs your phone, so a stolen password alone is much harder to use.',
    points: [
      'Turn it on for every account that offers it, starting with your email and your bank.',
      'Look for it in each account\'s security settings. It may be called 2-step verification, two-factor authentication or MFA.',
      'A code from an authenticator app is safer than a code by text message, but any 2-step verification is much better than none.',
      'Never read a code out to someone who contacted you.'
    ],
    note: 'A 2023 Microsoft study found that it lowered the risk of an account being taken over by more than 99 percent.'
  };
  const examples = [
    { text: 'password', note: 'One of the most guessed passwords there is.' },
    { text: 'Fluffy2015', note: 'A pet\'s name and a year: easy to find out.' },
    { text: 'P@ssw0rd!', note: 'Swapping letters for symbols barely helps.' },
    { text: 'sunny-garden-42', note: 'Words and a number: better, but short.' },
    { text: 'maple-rocket-whisper-canyon-tulip', note: 'Five random words: long and easy to remember.' },
    { text: 'Moon!Kettle7-Grape-Socks', note: 'Random words with a twist: very strong.' }
  ];
  const page = {
    title: 'How strong is your password?',
    intro: 'Type a password to see how long criminals with powerful computers could take to guess it, and what would make it stronger.',
    privacy: 'This app does not save or send what you type, and it is cleared when you leave this page. On a work or school computer, try a password like yours, not the real one.',
    placeholder: 'Type a password', show: 'Show', hide: 'Hide',
    meterTitle: 'Strength', crackTitle: 'Time to guess', checksTitle: 'Checklist',
    foundTitle: 'What makes it easier to guess', lessonsTitle: 'Good password habits', examplesTitle: 'Examples',
    examplesNote: 'Select one to see how it rates. These are only examples: do not use them.'
  };

  return { check, lessons, mfa, examples, page, lists: { common: COMMON, phrases: PHRASES, words: WORDS, names: NAMES, fold: FOLD } };
}));
