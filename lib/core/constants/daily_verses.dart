class DailyVerse {
  const DailyVerse(this.text, this.reference);

  final String text;
  final String reference;

  static const maxTextLength = 400;
  static const maxReferenceLength = 60;

  /// A month has at most this many days, so more verses could never be used.
  static const maxPerMonth = 31;

  /// Verses typed one to a line, each as the verse, a dash, then where it is
  /// written: `The LORD is my shepherd; I shall not want. - Psalm 23:1`. A short
  /// dash or a long one both work, and blank lines are ignored. [problem] says
  /// what to fix, naming the line, when anything is wrong.
  static ({List<DailyVerse> verses, String? problem}) parseLines(String input) {
    final split = RegExp(r'^(.+)\s+[\u2014\u2013-]\s+(.+)$');
    final verses = <DailyVerse>[];
    final lines = input.split(RegExp(r'\r?\n'));
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final m = split.firstMatch(line);
      final text = m?.group(1)!.trim() ?? '';
      final reference = m?.group(2)!.trim() ?? '';
      if (text.isEmpty || reference.isEmpty) {
        return (
          verses: const <DailyVerse>[],
          problem: 'Line ${i + 1} needs a dash and where the verse is written, '
              'like: The LORD is my shepherd. - Psalm 23:1',
        );
      }
      if (text.length > maxTextLength) {
        return (
          verses: const <DailyVerse>[],
          problem: 'Line ${i + 1} is too long (most is $maxTextLength letters)',
        );
      }
      if (reference.length > maxReferenceLength) {
        return (
          verses: const <DailyVerse>[],
          problem: 'Line ${i + 1}: where the verse is written is too long',
        );
      }
      verses.add(DailyVerse(text, reference));
    }
    if (verses.length > maxPerMonth) {
      return (
        verses: const <DailyVerse>[],
        problem: 'A month has at most $maxPerMonth verses (this has ${verses.length})',
      );
    }
    return (verses: verses, problem: null);
  }

  /// The form [parseLines] reads back.
  static String toLines(List<DailyVerse> verses) =>
      verses.map((v) => '${v.text} - ${v.reference}').join('\n');
}

/// Public-domain (KJV) verses rotated one per calendar day.
const dailyVerses = [
  DailyVerse(
      'This is the day which the LORD hath made; we will rejoice and be glad in it.',
      'Psalm 118:24'),
  DailyVerse(
      'I am the bread of life: he that cometh to me shall never hunger; and he that believeth on me shall never thirst.',
      'John 6:35'),
  DailyVerse(
      'Trust in the LORD with all thine heart; and lean not unto thine own understanding.',
      'Proverbs 3:5'),
  DailyVerse('I can do all things through Christ which strengtheneth me.',
      'Philippians 4:13'),
  DailyVerse('The LORD is my shepherd; I shall not want.', 'Psalm 23:1'),
  DailyVerse(
      'Come unto me, all ye that labour and are heavy laden, and I will give you rest.',
      'Matthew 11:28'),
  DailyVerse(
      'God is our refuge and strength, a very present help in trouble.',
      'Psalm 46:1'),
  DailyVerse('Thy word is a lamp unto my feet, and a light unto my path.',
      'Psalm 119:105'),
  DailyVerse(
      'Enter into his gates with thanksgiving, and into his courts with praise: be thankful unto him, and bless his name.',
      'Psalm 100:4'),
  DailyVerse(
      'Fear thou not; for I am with thee: be not dismayed; for I am thy God.',
      'Isaiah 41:10'),
  DailyVerse(
      'And let us not be weary in well doing: for in due season we shall reap, if we faint not.',
      'Galatians 6:9'),
  DailyVerse(
      'Every man according as he purposeth in his heart, so let him give; not grudgingly, or of necessity: for God loveth a cheerful giver.',
      '2 Corinthians 9:7'),
  DailyVerse(
      'For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.',
      'John 3:16'),
  DailyVerse(
      'But they that wait upon the LORD shall renew their strength; they shall mount up with wings as eagles.',
      'Isaiah 40:31'),
  DailyVerse(
      'Rejoice evermore. Pray without ceasing. In every thing give thanks.',
      '1 Thessalonians 5:16-18'),
  DailyVerse(
      'And we know that all things work together for good to them that love God.',
      'Romans 8:28'),
];

/// December 2026, "Thanking God for Abundance of Rain": thanksgiving, rain,
/// harvest and plenty (KJV), in order from the 1st to the 31st.
const _december2026 = [
  DailyVerse(
      'While the earth remaineth, seedtime and harvest, and cold and heat, and summer and winter, and day and night shall not cease.',
      'Genesis 8:22'),
  DailyVerse(
      'And Elijah said unto Ahab, Get thee up, eat and drink; for there is a sound of abundance of rain.',
      '1 Kings 18:41'),
  DailyVerse(
      'Enter into his gates with thanksgiving, and into his courts with praise: be thankful unto him, and bless his name.',
      'Psalm 100:4'),
  DailyVerse(
      'Then I will give you rain in due season, and the land shall yield her increase, and the trees of the field shall yield their fruit.',
      'Leviticus 26:4'),
  DailyVerse(
      'That I will give you the rain of your land in his due season, the first rain and the latter rain, that thou mayest gather in thy corn, and thy wine, and thine oil.',
      'Deuteronomy 11:14'),
  DailyVerse(
      'The LORD shall open unto thee his good treasure, the heaven to give the rain unto thy land in his season, and to bless all the work of thine hand: and thou shalt lend unto many nations, and thou shalt not borrow.',
      'Deuteronomy 28:12'),
  DailyVerse(
      'Who giveth rain upon the earth, and sendeth waters upon the fields.',
      'Job 5:10'),
  DailyVerse(
      'For he maketh small the drops of water: they pour down rain according to the vapour thereof: Which the clouds do drop and distil upon man abundantly.',
      'Job 36:27-28'),
  DailyVerse(
      'Thou visitest the earth, and waterest it: thou greatly enrichest it with the river of God, which is full of water: thou preparest them corn, when thou hast so provided for it.',
      'Psalm 65:9'),
  DailyVerse(
      'Thou, O God, didst send a plentiful rain, whereby thou didst confirm thine inheritance, when it was weary.',
      'Psalm 68:9'),
  DailyVerse(
      'Sing unto the LORD with thanksgiving; sing praise upon the harp unto our God: Who covereth the heaven with clouds, who prepareth rain for the earth, who maketh grass to grow upon the mountains.',
      'Psalm 147:7-8'),
  DailyVerse(
      'Yea, the LORD shall give that which is good; and our land shall yield her increase.',
      'Psalm 85:12'),
  DailyVerse(
      'Let the people praise thee, O God; let all the people praise thee. Then shall the earth yield her increase; and God, even our own God, shall bless us.',
      'Psalm 67:5-6'),
  DailyVerse(
      'He watereth the hills from his chambers: the earth is satisfied with the fruit of thy works.',
      'Psalm 104:13'),
  DailyVerse(
      'For as the rain cometh down, and the snow from heaven, and returneth not thither, but watereth the earth, and maketh it bring forth and bud, that it may give seed to the sower, and bread to the eater.',
      'Isaiah 55:10'),
  DailyVerse(
      'Then shall he give the rain of thy seed, that thou shalt sow the ground withal; and bread of the increase of the earth, and it shall be fat and plenteous: in that day shall thy cattle feed in large pastures.',
      'Isaiah 30:23'),
  DailyVerse(
      'And I will make them and the places round about my hill a blessing; and I will cause the shower to come down in his season; there shall be showers of blessing.',
      'Ezekiel 34:26'),
  DailyVerse(
      'Then shall we know, if we follow on to know the LORD: his going forth is prepared as the morning; and he shall come unto us as the rain, as the latter and former rain unto the earth.',
      'Hosea 6:3'),
  DailyVerse(
      'Be glad then, ye children of Zion, and rejoice in the LORD your God: for he hath given you the former rain moderately, and he will cause to come down for you the rain, the former rain, and the latter rain in the first month.',
      'Joel 2:23'),
  DailyVerse(
      'Fear not, O land; be glad and rejoice: for the LORD will do great things.',
      'Joel 2:21'),
  DailyVerse(
      'Ask ye of the LORD rain in the time of the latter rain; so the LORD shall make bright clouds, and give them showers of rain, to every one grass in the field.',
      'Zechariah 10:1'),
  DailyVerse(
      'Bring ye all the tithes into the storehouse, that there may be meat in mine house, and prove me now herewith, saith the LORD of hosts, if I will not open you the windows of heaven, and pour you out a blessing, that there shall not be room enough to receive it.',
      'Malachi 3:10'),
  DailyVerse(
      'That ye may be the children of your Father which is in heaven: for he maketh his sun to rise on the evil and on the good, and sendeth rain on the just and on the unjust.',
      'Matthew 5:45'),
  DailyVerse(
      'Nevertheless he left not himself without witness, in that he did good, and gave us rain from heaven, and fruitful seasons, filling our hearts with food and gladness.',
      'Acts 14:17'),
  DailyVerse(
      'Thanks be unto God for his unspeakable gift.',
      '2 Corinthians 9:15'),
  DailyVerse(
      'And he prayed again, and the heaven gave rain, and the earth brought forth her fruit.',
      'James 5:18'),
  DailyVerse(
      'Be patient therefore, brethren, unto the coming of the Lord. Behold, the husbandman waiteth for the precious fruit of the earth, and hath long patience for it, until he receive the early and latter rain.',
      'James 5:7'),
  DailyVerse(
      'O give thanks unto the LORD, for he is good: for his mercy endureth for ever.',
      'Psalm 107:1'),
  DailyVerse(
      'Now he that ministereth seed to the sower both minister bread for your food, and multiply your seed sown, and increase the fruits of your righteousness.',
      '2 Corinthians 9:10'),
  DailyVerse(
      'In every thing give thanks: for this is the will of God in Christ Jesus concerning you.',
      '1 Thessalonians 5:18'),
  DailyVerse(
      'Thou crownest the year with thy goodness; and thy paths drop fatness.',
      'Psalm 65:11'),
];

/// Months whose verses follow the church's theme, keyed `year * 100 + month`.
const themedVerses = {202612: _december2026};

/// The month's verse for [date], in this order: the verses typed into the app
/// for that month's theme ([typed], one for each day in turn), the ones that
/// came with the app for the month, then the general verses, one a day in turn.
DailyVerse verseForDate(DateTime date, {List<DailyVerse> typed = const []}) {
  if (typed.isNotEmpty) return typed[(date.day - 1) % typed.length];
  final themed = themedVerses[date.year * 100 + date.month];
  if (themed != null) return themed[(date.day - 1) % themed.length];
  final dayOfYear = date.difference(DateTime(date.year)).inDays;
  return dailyVerses[dayOfYear % dailyVerses.length];
}
