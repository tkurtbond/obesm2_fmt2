MODULE Besm2Text; (* What this program needs of text that Ropes doesn't have *)

(* Every string in this program is a Ropes.Rope, and callers use Ropes
   directly for whatever it provides.  This module adds only what it
   lacks, or names it as the Ada version does: decimal integers, the
   width of UTF-8 text in characters, the Ada version's trimming and case
   folding (Ropes' own differ from them: see Trim and FoldCI), a growable
   list of ropes with Join and a stable sort, and a flat copy for the few
   procedures that take an ARRAY OF CHAR.  Most of these are now thin
   wrappers of Ropes' own: Ropes took them over from here and from the
   other programs that use it (Ropes' PLAN.md, Phase E1).  It replaces the Buffer port's Besm2Str, which had its own
   string and buffer types (PLAN.md, section 1).

   The empty rope is NIL, so "" and "absent" can't be told apart by the
   rope alone.  Lengths are in bytes; DisplayLength counts UTF-8
   characters.

   Independent of Fyaml, like the Ada Text_Layout, so it can be tested
   without YAML. *)

IMPORT Ropes;

TYPE
  Rope* = Ropes.Rope;

  (* A flat, 0X-terminated copy of a rope: see Chars. *)
  String* = Ropes.Chars;

  Items* = Ropes.Pieces;

  (* A growable list of ropes: items[0 .. n-1], any of which may be NIL
     (the empty rope).  Clear a List before its first use: a local one
     is not initialized. *)
  List* = RECORD
    items-: Items;
    n-: INTEGER
  END;

VAR
  (* The characters Trim strips. *)
  blanks: Ropes.CharSet;

(* ---- Building ---- *)

(* Appends the text of s, up to its first 0X, to r.  r must have been
   set before (to NIL, for a rope being built up): voc doesn't zero
   local variables. *)
PROCEDURE Add*(VAR r: Rope; s: ARRAY OF CHAR);
BEGIN r := Ropes.AppendString(r, s)
END Add;

(* i in decimal, with a leading "-" if negative and no blanks, as the
   Ada version's Trim (Integer'Image (i), Left). *)
PROCEDURE Int*(i: INTEGER): Rope;
BEGIN RETURN Ropes.FromInt(i)
END Int;

(* Appends i, as Int writes it, to r. *)
PROCEDURE AddInt*(VAR r: Rope; i: INTEGER);
BEGIN r := Ropes.Cat(r, Ropes.FromInt(i))
END AddInt;

(* ---- Measuring and trimming ---- *)

(* The number of characters in r, UTF-8 text -- not its length in
   bytes, which is Ropes.Length.  Counts every byte that isn't a UTF-8
   continuation byte (80X..0BFX); doesn't check that r is well-formed
   UTF-8.  The column widths of the grid tables are measured with this,
   as besm2-rst.scm's are with Chicken's character-counting
   string-length; with a byte count, a column holding a curly quote
   or a "×" would come out narrow and the table borders wouldn't line
   up.  Ropes.Utf8Length. *)
PROCEDURE DisplayLength*(r: Rope): LONGINT;
BEGIN RETURN Ropes.Utf8Length(r)
END DisplayLength;

(* r without leading and trailing blanks, tabs, line feeds and carriage
   returns.  All four, not just blanks: a YAML literal block scalar
   ("details: |") ends with a newline, which besm2-rst.scm's
   string-trim-both removes, and which would otherwise end up in the
   middle of a sentence in the output (a bug the Ada port hit with
   Ada.Strings.Fixed.Trim, which strips only blanks).  Ropes.TrimSet with
   those four; not Ropes.Trim, which strips form feeds too; the Ada
   version keeps them.  r itself if there is nothing to strip. *)
PROCEDURE Trim*(r: Rope): Rope;
BEGIN RETURN Ropes.TrimSet(r, blanks)
END Trim;

(* ---- Case-insensitive order ---- *)

(* Ada.Characters.Handling.To_Lower, which the Ada version sorts with:
   it lowers A..Z and also the Latin-1 capitals C0X..DEX except D7X.
   In UTF-8 those are lead bytes, so this doesn't lower non-ASCII
   letters, but it does move names starting with some of them (C3X,
   for example, becomes E3X) relative to others.  Copied as is so that
   names sort as they do in the Ada version (the Buffer port's PLAN.md,
   open questions).  Ropes.LowerChar, and so Ropes.CompareNoCase, fold
   A..Z only. *)
PROCEDURE Lower(c: CHAR): CHAR;
BEGIN
  IF ((c >= "A") & (c <= "Z")) OR ((c >= 0C0X) & (c <= 0DEX) & (c # 0D7X)) THEN
    RETURN CHR(ORD(c) + 32)
  END;
  RETURN c
END Lower;

(* r with every byte lowered as the Ada version lowers it: the key
   names are sorted by. *)
PROCEDURE FoldCI*(r: Rope): Rope;
BEGIN RETURN Ropes.Map(r, Lower)
END FoldCI;

(* TRUE if a comes before b ignoring case, as the Ada version's CI_Less:
   both lowered, then compared byte by byte, a proper prefix first.
   SortCI's order. *)
PROCEDURE LessCI*(a, b: Rope): BOOLEAN;
  VAR ka, kb: Rope;
BEGIN
  ka := FoldCI(a); kb := FoldCI(b);
  RETURN Ropes.Compare(ka, kb) < 0
END LessCI;

(* ---- List ---- *)

PROCEDURE Clear*(VAR l: List);
BEGIN l.items := NIL; l.n := 0
END Clear;

PROCEDURE Append*(VAR l: List; r: Rope);
  VAR t: Items; i: INTEGER;
BEGIN
  IF l.items = NIL THEN NEW(l.items, 8); l.n := 0
  ELSIF l.n = LEN(l.items^) THEN
    NEW(t, 2 * l.n);
    FOR i := 0 TO l.n - 1 DO t[i] := l.items[i] END;
    l.items := t
  END;
  l.items[l.n] := r; INC(l.n)
END Append;

(* The items joined with sep between them; NIL (empty) for an empty
   list. *)
PROCEDURE Join*(l: List; sep: ARRAY OF CHAR): Rope;
BEGIN RETURN Ropes.Join(l.items, 0, l.n, sep)
END Join;

(* Sorts l by LessCI, stably: Ropes.Sort, a merge sort.  LessCI folds
   both names on every comparison, but the lists here are a handful of
   items. *)
PROCEDURE SortCI*(VAR l: List);
BEGIN Ropes.Sort(l.items, 0, l.n, LessCI)
END SortCI;

(* ---- Flat copies ---- *)

(* The text of r as a 0X-terminated array of exactly Length(r) + 1
   characters, for the procedures that take an ARRAY OF CHAR: Err.String,
   Platform's and olibfyaml's file names.  Never NIL.  Output goes
   through Besm2Out.Rope instead, which doesn't copy.  Ropes.ToChars. *)
PROCEDURE Chars*(r: Rope): String;
BEGIN RETURN Ropes.ToChars(r)
END Chars;

PROCEDURE Init;
BEGIN
  Ropes.MakeCharSet(" ", blanks);
  blanks.has[09H] := TRUE; blanks.has[0AH] := TRUE; blanks.has[0DH] := TRUE
END Init;

BEGIN
  Init
END Besm2Text.
