# Insert the additive go_*grouping helpers just before SnowballProgram's final
# class-closing brace.
#   awk -f insert_helpers.awk -v GO=go_grouping.java SnowballProgram.java
{ buf[NR] = $0 }
END {
  li = NR
  while (li > 0 && buf[li] !~ /^[[:space:]]*}[[:space:]]*$/) li--
  for (i = 1; i < li; i++) print buf[i]
  while ((getline l < GO) > 0) print l
  print "}"
}
