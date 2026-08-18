  // ---------------------------------------------------------------------------
  // keytec/solr-de-stemmer: Snowball 3.x grouping helpers.
  //
  // The Snowball 3.1.1 German stemmer emits calls to go_in_grouping /
  // go_out_grouping (and their backward _b variants), which Lucene's bundled
  // SnowballProgram (Snowball snapshot from 2024-03) does not yet provide.
  // These four methods are PURELY ADDITIVE - they only add new methods and touch
  // no existing state or behaviour, so every other language stemmer that shares
  // this runtime is unaffected. Bodies are taken verbatim from the Snowball 3.1.1
  // runtime (BSD-3-Clause); they operate on Lucene's existing char[] `current`
  // buffer and the cursor / limit / limit_backward fields.
  // ---------------------------------------------------------------------------
  protected boolean go_in_grouping(char[] s, int min, int max) {
    while (cursor < limit) {
      int ch = current[cursor];
      if (ch > max || ch < min) return true;
      ch -= min;
      if ((s[ch >> 3] & (0X1 << (ch & 0X7))) == 0) return true;
      cursor++;
    }
    return false;
  }

  protected boolean go_in_grouping_b(char[] s, int min, int max) {
    while (cursor > limit_backward) {
      int ch = current[cursor - 1];
      if (ch > max || ch < min) return true;
      ch -= min;
      if ((s[ch >> 3] & (0X1 << (ch & 0X7))) == 0) return true;
      cursor--;
    }
    return false;
  }

  protected boolean go_out_grouping(char[] s, int min, int max) {
    while (cursor < limit) {
      int ch = current[cursor];
      if (ch <= max && ch >= min) {
        ch -= min;
        if ((s[ch >> 3] & (0X1 << (ch & 0X7))) != 0) return true;
      }
      cursor++;
    }
    return false;
  }

  protected boolean go_out_grouping_b(char[] s, int min, int max) {
    while (cursor > limit_backward) {
      int ch = current[cursor - 1];
      if (ch <= max && ch >= min) {
        ch -= min;
        if ((s[ch >> 3] & (0X1 << (ch & 0X7))) != 0) return true;
      }
      cursor--;
    }
    return false;
  }
