(* Base of every element that holds others; only containers may sit directly on a screen. Containers fill
   the room their parent gives them unless AutoSize is turned off. *)
{attribute 'hmi_default' := 'AutoSize := TRUE'}
FUNCTION_BLOCK ABSTRACT HmiContainer EXTENDS HmiElement
  VAR_INPUT
    {attribute 'hmi_color'}
    Fill : UDINT := COLOR.Transparent;
  END_VAR
  VAR
    (* The children in layout order, linked through the elements themselves; N of them. *)
    FirstKid, LastKid : POINTER TO HmiElement;
    N : DINT;
  END_VAR

  (* Takes a child as the last one. *)
  METHOD INTERNAL AddChild : BOOL
    VAR_INPUT Child : POINTER TO HmiElement; END_VAR
    AddChild := InsertChild(Child, NULL);
  END_METHOD
  (* Takes a child before Before, one of the children, or as the last one when Before is NULL. FALSE for an element
     that is already a child or a part somewhere: it has to be let go first. *)
  METHOD INTERNAL InsertChild : BOOL
    VAR_INPUT Child, Before : POINTER TO HmiElement; END_VAR
    VAR c, prev : POINTER TO HmiElement; END_VAR
    IF Child = 0 THEN
      RETURN;
    END_IF;
    IF Child^.IsKid() THEN
      RETURN;
    END_IF;
    prev := LastKid;
    IF Before <> 0 THEN
      prev := NULL;
      c := FirstKid;
      WHILE c <> 0 AND c <> Before DO
        prev := c;
        c := c^.NextKid();
      END_WHILE;
      IF c = 0 THEN
        RETURN;
      END_IF;
    END_IF;
    Child^.SetNextKid(Before);
    IF prev = 0 THEN
      FirstKid := Child;
    ELSE
      prev^.SetNextKid(Child);
    END_IF;
    IF Before = 0 THEN
      LastKid := Child;
    END_IF;
    Child^.SetKid(TRUE);
    N := N + 1;
    InsertChild := TRUE;
  END_METHOD
  (* Lets a child go; FALSE when it is not one. *)
  METHOD INTERNAL RemoveChild : BOOL
    VAR_INPUT Child : POINTER TO HmiElement; END_VAR
    VAR c, prev : POINTER TO HmiElement; END_VAR
    c := FirstKid;
    WHILE c <> 0 AND c <> Child DO
      prev := c;
      c := c^.NextKid();
    END_WHILE;
    IF c = 0 THEN
      RETURN;
    END_IF;
    IF prev = 0 THEN
      FirstKid := c^.NextKid();
    ELSE
      prev^.SetNextKid(c^.NextKid());
    END_IF;
    IF LastKid = c THEN
      LastKid := prev;
    END_IF;
    c^.SetNextKid(NULL);
    c^.SetKid(FALSE);
    N := N - 1;
    RemoveChild := TRUE;
  END_METHOD
END_FUNCTION_BLOCK

(* Base of the stacks. Children with AutoSize take their Span, a percent of the length the other children leave,
   scaled down when the spans add up to more than 100; the others keep their measured size and shrink in proportion,
   within their minimum, when they do not fit. Every child fills the stack across. *)
FUNCTION_BLOCK ABSTRACT HmiStack EXTENDS HmiContainer
  VAR_INPUT
    Gap : DINT := 8;
    Padding : DINT := 0;
  END_VAR

  (* TRUE: children side by side, left to right; FALSE: top to bottom. *)
  METHOD PROTECTED SideBySide : BOOL
    SideBySide := FALSE;
  END_METHOD
  METHOD INTERNAL VisibleKids : DINT
    VAR c : POINTER TO HmiElement; END_VAR
    c := FirstKid;
    WHILE c <> 0 DO
      IF c^.Visible AND NOT c^.Floating THEN
        VisibleKids := VisibleKids + 1;
      END_IF;
      c := c^.NextKid();
    END_WHILE;
  END_METHOD
  METHOD OVERRIDE Place : BOOL
    VAR_INPUT PX, PY, PW, PH : DINT; END_VAR
    VAR
      pass : DINT;
      horiz, clamped : BOOL;
      main, cross, free, fixedLen, spans, den, avail, sumW, accW, w, share, t, lo, pos, cs, sz : DINT;
      c : POINTER TO HmiElement;
    END_VAR
    Left := PX;
    Top := PY;
    Width := MAX(PW, 0);
    Height := MAX(PH, 0);
    horiz := SideBySide();
    IF horiz THEN
      main := Width - 2 * Padding;
      cross := Height - 2 * Padding;
    ELSE
      main := Height - 2 * Padding;
      cross := Width - 2 * Padding;
    END_IF;
    IF VisibleKids() > 1 THEN
      main := main - Gap * (VisibleKids() - 1);
    END_IF;
    main := MAX(main, 0);
    (* Children that keep a pixel size first; children with AutoSize share what they leave. *)
    c := FirstKid;
    WHILE c <> 0 DO
      c^.SetLayFixed(NOT c^.Visible OR c^.Floating OR c^.BySpan());
      IF NOT c^.Visible OR c^.Floating THEN
        c^.SetLaySize(0);
      ELSIF c^.BySpan() THEN
        spans := spans + MAX(c^.Span, 0);
        c^.SetLaySize(0);
      ELSE
        c^.SetLaySize(c^.Basis(horiz));
        fixedLen := fixedLen + c^.GetLaySize();
      END_IF;
      c := c^.NextKid();
    END_WHILE;
    avail := MAX(main - fixedLen, 0);
    den := MAX(spans, 100);
    accW := 0;
    c := FirstKid;
    WHILE c <> 0 DO
      IF c^.BySpan() THEN
        w := MAX(c^.Span, 0);
        share := LINT_TO_DINT(DINT_TO_LINT(accW + w) * avail / den - DINT_TO_LINT(accW) * avail / den);
        accW := accW + w;
        c^.SetLaySize(c^.Limited(share, c^.MinAlong(horiz), c^.MaxAlong(horiz)));
      END_IF;
      c := c^.NextKid();
    END_WHILE;
    (* Pixel-sized children that do not fit shrink in proportion to their size, within their minimum; each pass fixes
       the children that hit it, so at most N + 1 passes. *)
    FOR pass := 0 TO N DO
      free := main;
      c := FirstKid;
      WHILE c <> 0 DO
        free := free - c^.GetLaySize();
        c := c^.NextKid();
      END_WHILE;
      IF free >= 0 THEN
        EXIT;
      END_IF;
      sumW := 0;
      c := FirstKid;
      WHILE c <> 0 DO
        IF NOT c^.IsLayFixed() THEN
          sumW := sumW + c^.GetLaySize();
        END_IF;
        c := c^.NextKid();
      END_WHILE;
      IF sumW = 0 THEN
        EXIT;
      END_IF;
      accW := 0;
      clamped := FALSE;
      c := FirstKid;
      WHILE c <> 0 DO
        sz := c^.GetLaySize();
        c^.SetLayWant(sz);
        IF NOT c^.IsLayFixed() THEN
          share := LINT_TO_DINT(DINT_TO_LINT(accW + sz) * free / sumW - DINT_TO_LINT(accW) * free / sumW);
          accW := accW + sz;
          t := sz + share;
          lo := c^.MinAlong(horiz);
          IF t < lo THEN
            c^.SetLaySize(MIN(lo, sz));
            c^.SetLayFixed(TRUE);
            clamped := TRUE;
          ELSIF t < 0 THEN
            c^.SetLaySize(0);
            c^.SetLayFixed(TRUE);
            clamped := TRUE;
          ELSE
            c^.SetLayWant(t);
          END_IF;
        END_IF;
        c := c^.NextKid();
      END_WHILE;
      IF NOT clamped THEN
        c := FirstKid;
        WHILE c <> 0 DO
          c^.SetLaySize(c^.GetLayWant());
          c := c^.NextKid();
        END_WHILE;
        EXIT;
      END_IF;
    END_FOR;
    pos := Padding;
    c := FirstKid;
    WHILE c <> 0 DO
      c^.SetFrame(FK, FOX, FOY, FClip, FCX, FCY, FCW, FCH, FALSE);
      IF c^.Visible AND NOT c^.Floating THEN
        cs := c^.Limited(cross, c^.MinAlong(NOT horiz), c^.MaxAlong(NOT horiz));
        sz := c^.GetLaySize();
        IF horiz THEN
          c^.Place(Left + pos, Top + Padding, sz, cs);
        ELSE
          c^.Place(Left + Padding, Top + pos, cs, sz);
        END_IF;
        pos := pos + sz + Gap;
      END_IF;
      c := c^.NextKid();
    END_WHILE;
    Place := TRUE;
  END_METHOD
  (* Along the stack: the children's sizes plus gaps; across it: the largest child. *)
  METHOD INTERNAL Natural : DINT
    VAR_INPUT Horizontal : BOOL; END_VAR
    VAR along : BOOL; acc : DINT; c : POINTER TO HmiElement; END_VAR
    along := SideBySide() = Horizontal;
    c := FirstKid;
    WHILE c <> 0 DO
      IF c^.Visible AND NOT c^.Floating THEN
        IF along THEN
          acc := acc + c^.StackBasis(Horizontal);
        ELSE
          acc := MAX(acc, c^.StackBasis(Horizontal));
        END_IF;
      END_IF;
      c := c^.NextKid();
    END_WHILE;
    IF along AND VisibleKids() > 1 THEN
      acc := acc + Gap * (VisibleKids() - 1);
    END_IF;
    (* An empty container keeps room for a drop target. *)
    IF N = 0 THEN
      acc := 48;
    END_IF;
    Natural := acc + 2 * Padding;
  END_METHOD
  METHOD PROTECTED OVERRIDE NaturalWidth : DINT
    NaturalWidth := Natural(TRUE);
  END_METHOD
  METHOD PROTECTED OVERRIDE NaturalHeight : DINT
    NaturalHeight := Natural(FALSE);
  END_METHOD
  METHOD PROTECTED OVERRIDE Draw : BOOL
    IF Fill <> COLOR.Transparent THEN
      HMI_FillRect(Left, Top, Width, Height, Sc(10), Fill);
    END_IF;
    Draw := TRUE;
  END_METHOD
END_FUNCTION_BLOCK

(* Lays its children out side by side, left to right, each as tall as the stack. *)
{attribute 'hmi_palette' := 'Containers'}
FUNCTION_BLOCK HmiVerticalStack EXTENDS HmiStack
  METHOD PROTECTED OVERRIDE SideBySide : BOOL
    SideBySide := TRUE;
  END_METHOD
END_FUNCTION_BLOCK

(* Lays its children out top to bottom, each as wide as the stack. *)
{attribute 'hmi_palette' := 'Containers'}
FUNCTION_BLOCK HmiHorizontalStack EXTENDS HmiStack
END_FUNCTION_BLOCK

(* Free placement for process diagrams. Children sit at X, Y in the diagram's units and are drawn at the size they
   have, whatever the room: the diagram never scales by itself, and a drawing larger than its room pans. Only a
   diagram that sets both DesignW and DesignH scales that fixed drawing to its room, down to MinScalePct. *)
{attribute 'hmi_palette' := 'Containers'}
FUNCTION_BLOCK HmiDiagram EXTENDS HmiContainer
  VAR_INPUT
    (* Fixed drawing size that is scaled to the room; both 0, the default, means no scaling. *)
    DesignW : DINT := 0;
    DesignH : DINT := 0;
    (* With DesignW and DesignH: smallest scale in percent, at least 1, before the drawing pans instead. *)
    MinScalePct : DINT := 50;
    (* Snap step the designer uses when moving children, in design units. *)
    Grid : DINT := 10;
    {attribute 'hmi_color'}
    Border : UDINT := COLOR.Transparent;
  END_VAR
  VAR_OUTPUT
    (* Current scale in percent. *)
    ScalePct : DINT;
  END_VAR
  VAR
    kq16, panX, panY, lastX, lastY, offX, offY, cw, ch, dw, dh : DINT;
    panning : BOOL;
  END_VAR

  (* The drawing's size in design units: DesignW and DesignH, else the children's reach plus a grid step. *)
  METHOD PRIVATE Measure : BOOL
    VAR c : POINTER TO HmiElement; ex, ey : DINT; END_VAR
    ex := 0;
    ey := 0;
    IF DesignW <= 0 OR DesignH <= 0 THEN
      c := FirstKid;
      WHILE c <> 0 DO
        ex := MAX(ex, c^.X + c^.Basis(TRUE));
        ey := MAX(ey, c^.Y + c^.Basis(FALSE));
        c := c^.NextKid();
      END_WHILE;
    END_IF;
    dw := SEL(DesignW > 0, MAX(ex + MAX(Grid, 0), 240), DesignW);
    dh := SEL(DesignH > 0, MAX(ey + MAX(Grid, 0), 140), DesignH);
    Measure := TRUE;
  END_METHOD
  METHOD PROTECTED OVERRIDE NaturalWidth : DINT
    Measure();
    NaturalWidth := SEL(DesignW > 0, dw, DesignW / 2);
  END_METHOD
  METHOD PROTECTED OVERRIDE NaturalHeight : DINT
    Measure();
    NaturalHeight := SEL(DesignH > 0, dh, DesignH / 2);
  END_METHOD
  METHOD PROTECTED OVERRIDE TakesInput : BOOL
    TakesInput := CanPan();
  END_METHOD
  METHOD INTERNAL CanPan : BOOL
    CanPan := cw > Width OR ch > Height;
  END_METHOD
  METHOD OVERRIDE Place : BOOL
    VAR_INPUT PX, PY, PW, PH : DINT; END_VAR
    VAR c : POINTER TO HmiElement; nk, nox, noy, sx, sy, sw, sh : DINT; fixed : BOOL; END_VAR
    Left := PX;
    Top := PY;
    Width := MAX(PW, 0);
    Height := MAX(PH, 0);
    Measure();
    fixed := DesignW > 0 AND DesignH > 0;
    IF fixed THEN
      kq16 := LINT_TO_DINT(MIN(DINT_TO_LINT(Width) * 65536 / MAX(dw, 1), DINT_TO_LINT(Height) * 65536 / MAX(dh, 1)));
      kq16 := MAX(kq16, MAX(MinScalePct, 1) * 65536 / 100);
    ELSE
      kq16 := 65536;
    END_IF;
    ScalePct := kq16 * 100 / 65536;
    cw := LINT_TO_DINT(DINT_TO_LINT(dw) * kq16 / 65536);
    ch := LINT_TO_DINT(DINT_TO_LINT(dh) * kq16 / 65536);
    (* A fixed drawing is centred in its room; one that grows with its children stays at the top left, so adding a
       child moves nothing. *)
    IF cw <= Width THEN
      offX := SEL(fixed, 0, (Width - cw) / 2);
      panX := 0;
    ELSE
      panX := LIMIT(Width - cw, panX, 0);
      offX := panX;
    END_IF;
    IF ch <= Height THEN
      offY := SEL(fixed, 0, (Height - ch) / 2);
      panY := 0;
    ELSE
      panY := LIMIT(Height - ch, panY, 0);
      offY := panY;
    END_IF;
    (* Children's frame: design units to this element's units to the screen, clipped to the diagram. *)
    nk := LINT_TO_DINT(DINT_TO_LINT(FK) * kq16 / 65536);
    nox := ScrX(Left + offX);
    noy := ScrY(Top + offY);
    sx := ScrX(Left);
    sy := ScrY(Top);
    sw := ScrLen(Width);
    sh := ScrLen(Height);
    IF FClip THEN
      sw := MIN(sx + sw, FCX + FCW);
      sh := MIN(sy + sh, FCY + FCH);
      sx := MAX(sx, FCX);
      sy := MAX(sy, FCY);
      sw := MAX(sw - sx, 0);
      sh := MAX(sh - sy, 0);
    END_IF;
    c := FirstKid;
    WHILE c <> 0 DO
      c^.SetFrame(nk, nox, noy, TRUE, sx, sy, sw, sh, TRUE);
      c^.Place(c^.X, c^.Y, c^.Basis(TRUE), c^.Basis(FALSE));
      c := c^.NextKid();
    END_WHILE;
    Place := TRUE;
  END_METHOD
  METHOD PROTECTED OVERRIDE Input : BOOL
    IF NOT Shown() THEN
      panning := FALSE;
      RETURN;
    END_IF;
    IF HMI_PtrPressed() AND PointerOver() AND CanPan() THEN
      panning := TRUE;
      lastX := HMI_PtrX();
      lastY := HMI_PtrY();
      HMI_PtrConsume();
      Input := TRUE;
    ELSIF panning THEN
      IF HMI_PtrDown() AND HMI_PtrX() <> -1000000000 THEN
        panX := panX + HMI_PtrX() - lastX;
        panY := panY + HMI_PtrY() - lastY;
        lastX := HMI_PtrX();
        lastY := HMI_PtrY();
      ELSE
        panning := FALSE;
      END_IF;
    END_IF;
  END_METHOD
  METHOD PROTECTED OVERRIDE Draw : BOOL
    IF DesignMode() THEN
      RecordBounds(-(Id * 8 + 7) - 1, Left + offX, Top + offY, kq16, 0, FALSE);
    END_IF;
    IF Fill <> COLOR.Transparent THEN
      HMI_FillRect(Left, Top, Width, Height, 0, Fill);
    END_IF;
    IF Border <> COLOR.Transparent THEN
      HMI_StrokeRect(Left, Top, Width, Height, 0, Sc(1), Border);
    END_IF;
    (* Scroll hints while the drawing is larger than its room. *)
    IF cw > Width THEN
      HMI_FillRect(Left - offX * Width / cw, Top + Height - Sc(5), Width * Width / cw, Sc(4), Sc(2),
        HMI_Alpha(COLOR.TextMuted, 50));
    END_IF;
    IF ch > Height THEN
      HMI_FillRect(Left + Width - Sc(5), Top - offY * Height / ch, Sc(4), Height * Height / ch, Sc(2),
        HMI_Alpha(COLOR.TextMuted, 50));
    END_IF;
    Draw := TRUE;
  END_METHOD
END_FUNCTION_BLOCK

(* Base of a widget made of other widgets. Its parts are elements it declares, placed at X, Y in the widget's own
   drawing, which has the size DesignSize gives, or without one is as large as the parts reach. The drawing scales
   with the widget's box, keeping its proportions,
   and is centred in it. The block's code runs every frame after the screen's, before anything is placed and drawn:
   what it gives its parts shows in that frame, and what it reads from them is what the last input left. The HMI
   build generates Build and Run. *)
FUNCTION_BLOCK ABSTRACT HmiComposite EXTENDS HmiElement
  VAR
    PartFirst, PartLast : POINTER TO HmiElement;
    Built : BOOL;
    dw, dh : DINT;
    sw, sh : DINT;
  END_VAR

  (* Generated: adds the parts and connects their pipes. *)
  METHOD PROTECTED Build : BOOL
    Build := TRUE;
  END_METHOD
  (* Generated: the block's code. *)
  METHOD PROTECTED Run : BOOL
    Run := TRUE;
  END_METHOD
  (* Gives the drawing a size of its own, in logical units. *)
  METHOD PROTECTED DesignSize : BOOL
    VAR_INPUT W, H : DINT; END_VAR
    sw := W;
    sh := H;
    DesignSize := TRUE;
  END_METHOD
  (* Adds a part, drawn over the parts added before it. FALSE for an element that is already a part or a child. *)
  METHOD PROTECTED AddPart : BOOL
    VAR_INPUT Element : POINTER TO HmiElement; END_VAR
    IF Element = 0 THEN
      RETURN;
    END_IF;
    IF Element^.IsKid() THEN
      RETURN;
    END_IF;
    Element^.SetKid(TRUE);
    Element^.SetNextKid(NULL);
    IF PartLast = 0 THEN
      PartFirst := Element;
    ELSE
      PartLast^.SetNextKid(Element);
    END_IF;
    PartLast := Element;
    AddPart := TRUE;
  END_METHOD
  METHOD PROTECTED Connect : BOOL
    VAR_INPUT Pipe : POINTER TO HmiPipe; Source, Target : POINTER TO HmiElement; Prior : POINTER TO HmiPipe; END_VAR
    IF Pipe <> 0 THEN
      Connect := Pipe^.Connect(Source, Target, Prior);
    END_IF;
  END_METHOD
  METHOD PROTECTED PipeTables : BOOL
    VAR_INPUT Pipe : POINTER TO HmiPipe; ShapeTable : POINTER TO HMI_PIPE_TABLE; ShapeCount, ShapeRoom : INT;
      RouteTable : POINTER TO HMI_PIPE_TABLE; RouteRoom : INT; END_VAR
    IF Pipe <> 0 THEN
      PipeTables := Pipe^.SetTables(ShapeTable, ShapeCount, ShapeRoom, RouteTable, RouteRoom);
    END_IF;
  END_METHOD
  METHOD INTERNAL OVERRIDE Mount : BOOL
    IF NOT Built THEN
      Built := TRUE;
      Build();
    END_IF;
    Mount := TRUE;
  END_METHOD
  METHOD INTERNAL OVERRIDE FirstPart : POINTER TO HmiElement
    FirstPart := PartFirst;
  END_METHOD
  (* The drawing's size: the one given, else how far the parts reach from its top left corner, hidden ones too. *)
  METHOD PRIVATE Measure : BOOL
    VAR c : POINTER TO HmiElement; END_VAR
    IF sw > 0 AND sh > 0 THEN
      dw := sw;
      dh := sh;
      Measure := TRUE;
      RETURN;
    END_IF;
    dw := 1;
    dh := 1;
    c := PartFirst;
    WHILE c <> 0 DO
      dw := MAX(dw, c^.X + c^.MeasureWidth());
      dh := MAX(dh, c^.Y + c^.MeasureHeight());
      c := c^.NextKid();
    END_WHILE;
    Measure := TRUE;
  END_METHOD
  METHOD PROTECTED OVERRIDE NaturalWidth : DINT
    Measure();
    NaturalWidth := dw;
  END_METHOD
  METHOD PROTECTED OVERRIDE NaturalHeight : DINT
    Measure();
    NaturalHeight := dh;
  END_METHOD
  METHOD OVERRIDE Place : BOOL
    VAR_INPUT PX, PY, PW, PH : DINT; END_VAR
    VAR c : POINTER TO HmiElement; k, nk, cw, ch : DINT; END_VAR
    Left := PX;
    Top := PY;
    Width := MAX(PW, 0);
    Height := MAX(PH, 0);
    Measure();
    k := LINT_TO_DINT(MIN(DINT_TO_LINT(Width) * 65536 / dw, DINT_TO_LINT(Height) * 65536 / dh));
    cw := LINT_TO_DINT(DINT_TO_LINT(dw) * k / 65536);
    ch := LINT_TO_DINT(DINT_TO_LINT(dh) * k / 65536);
    nk := LINT_TO_DINT(DINT_TO_LINT(FK) * k / 65536);
    c := PartFirst;
    WHILE c <> 0 DO
      c^.SetFrame(nk, ScrX(Left + (Width - cw) / 2), ScrY(Top + (Height - ch) / 2), FClip, FCX, FCY, FCW, FCH, FALSE);
      c^.Place(c^.X, c^.Y, c^.MeasureWidth(), c^.MeasureHeight());
      c := c^.NextKid();
    END_WHILE;
    Place := TRUE;
  END_METHOD
  METHOD INTERNAL OVERRIDE Update : BOOL
    Update := Run();
  END_METHOD
END_FUNCTION_BLOCK
