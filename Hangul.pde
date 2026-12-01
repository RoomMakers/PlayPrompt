// 한글 자모 합치기 (두벌식)
// 맥에서는 Processing 창이 한글 입력기의 "조합"을 받지 못해서 keyTyped 로 자모가 하나씩 들어온다
// (ㄱ ㅔ ㅇ ㅣ ㅁ ㅂ ㅏ ㅇ). 그래서 입력창에서 직접 글자로 합친다 → "게임방".
// 윈도우처럼 완성된 글자가 들어오면 그대로 붙인다.
//   완성 글자 = 0xAC00 + (초성 * 21 + 중성) * 28 + 종성      (유니코드 한글 음절 규칙)

final String H_CHO  = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ";                       // 초성 19
final String H_JUNG = "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ";                   // 중성 21
final String H_JONG = " ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ";      // 종성 28 (0 = 없음)
// 겹받침 / 겹모음: {앞, 뒤, 합친 것}
final String[] H_JONG_PAIR = { "ㄱㅅㄳ", "ㄴㅈㄵ", "ㄴㅎㄶ", "ㄹㄱㄺ", "ㄹㅁㄻ", "ㄹㅂㄼ", "ㄹㅅㄽ", "ㄹㅌㄾ", "ㄹㅍㄿ", "ㄹㅎㅀ", "ㅂㅅㅄ" };
final String[] H_JUNG_PAIR = { "ㅗㅏㅘ", "ㅗㅐㅙ", "ㅗㅣㅚ", "ㅜㅓㅝ", "ㅜㅔㅞ", "ㅜㅣㅟ", "ㅡㅣㅢ" };

boolean isJamoCons(char c) { return c >= 'ㄱ' && c <= 'ㅎ'; }
boolean isJamoVowel(char c) { return c >= 'ㅏ' && c <= 'ㅣ'; }
boolean isSyllable(char c) { return c >= 0xAC00 && c <= 0xD7A3; }

char syllable(int cho, int jung, int jong) { return (char) (0xAC00 + (cho * 21 + jung) * 28 + jong); }
int choOf(char s)  { return (s - 0xAC00) / 28 / 21; }
int jungOf(char s) { return (s - 0xAC00) / 28 % 21; }
int jongOf(char s) { return (s - 0xAC00) % 28; }

// 두 자모를 합친 것 (없으면 0)
char pairJoin(String[] table, char a, char b) {
  for (String p : table) if (p.charAt(0) == a && p.charAt(1) == b) return p.charAt(2);
  return 0;
}
// 합친 자모를 둘로 나누기 (없으면 null)
String pairSplit(String[] table, char ab) {
  for (String p : table) if (p.charAt(2) == ab) return p.substring(0, 2);
  return null;
}

// last = 지금 조합 중인 마지막 글자 (없으면 0), c = 새로 들어온 자모
// 돌려주는 값: 마지막 글자를 바꿀 내용 (1~2글자). null 이면 조합 불가 → c 를 그냥 뒤에 붙임
String hangulJoin(char last, char c) {
  if (last == 0) return null;
  if (isJamoCons(c)) {
    if (isSyllable(last)) {
      int jong = jongOf(last);
      if (jong == 0) {                                          // 받침 없음 → 받침으로
        int j = H_JONG.indexOf(c);
        if (j > 0) return "" + syllable(choOf(last), jungOf(last), j);
      } else {                                                  // 받침 + 자음 → 겹받침 (ㄹ+ㄱ = ㄺ)
        char both = pairJoin(H_JONG_PAIR, H_JONG.charAt(jong), c);
        if (both != 0) return "" + syllable(choOf(last), jungOf(last), H_JONG.indexOf(both));
      }
    }
    return null;
  }
  if (isJamoVowel(c)) {
    if (isJamoCons(last) && H_CHO.indexOf(last) >= 0)          // 자음 + 모음 → 글자 (ㄱ+ㅔ = 게)
      return "" + syllable(H_CHO.indexOf(last), H_JUNG.indexOf(c), 0);
    if (isJamoVowel(last)) {                                    // 모음 + 모음 → 겹모음
      char both = pairJoin(H_JUNG_PAIR, last, c);
      return both != 0 ? "" + both : null;
    }
    if (isSyllable(last)) {
      int jong = jongOf(last);
      if (jong == 0) {                                          // 받침 없는 글자 + 모음 → 겹모음 (오+ㅏ = 와)
        char both = pairJoin(H_JUNG_PAIR, H_JUNG.charAt(jungOf(last)), c);
        if (both != 0) return "" + syllable(choOf(last), H_JUNG.indexOf(both), 0);
        return null;
      }
      // 받침이 다음 글자의 초성으로 넘어감 (겜 + ㅣ → 게미, 닭 + ㅏ → 달가)
      char jc = H_JONG.charAt(jong);
      String sp = pairSplit(H_JONG_PAIR, jc);
      char keep = sp == null ? ' ' : sp.charAt(0), move = sp == null ? jc : sp.charAt(1);
      int newJong = sp == null ? 0 : H_JONG.indexOf(keep);
      int cho = H_CHO.indexOf(move);
      if (cho < 0) return null;
      return "" + syllable(choOf(last), jungOf(last), newJong) + syllable(cho, H_JUNG.indexOf(c), 0);
    }
  }
  return null;
}

// 조합 중인 글자에서 마지막 자모 하나만 지우기 (게임 → 게이 → 게ㅇ ...). 지울 게 없으면 "" (글자 통째로 지움)
String hangulBack(char last) {
  if (isSyllable(last)) {
    int jong = jongOf(last);
    if (jong > 0) {
      String sp = pairSplit(H_JONG_PAIR, H_JONG.charAt(jong));
      return "" + syllable(choOf(last), jungOf(last), sp == null ? 0 : H_JONG.indexOf(sp.charAt(0)));
    }
    String sp = pairSplit(H_JUNG_PAIR, H_JUNG.charAt(jungOf(last)));
    if (sp != null) return "" + syllable(choOf(last), H_JUNG.indexOf(sp.charAt(0)), 0);
    return "" + H_CHO.charAt(choOf(last));
  }
  if (isJamoVowel(last)) {
    String sp = pairSplit(H_JUNG_PAIR, last);
    if (sp != null) return "" + sp.charAt(0);
  }
  return "";
}
