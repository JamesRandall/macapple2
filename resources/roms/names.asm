; What instructions are called, for LIST and the IIe’s assembler: runs of eight, by the top three bits of the opcode.
;
; Copyright (c) 2026 the MacApple2 authors. GPL 3.

names:
sums:   .asc "ORAANDEORADCSTALDACMPSBC"
shifts: .asc "ASLROLLSRRORSTXLDXDECINC"
moves:  .asc "TXATAXDEXNOP"
stacks: .asc "PHPPLPPHAPLADEYTAYINYINX"
jumps:  .asc "BPLBMIBVCBVSBCCBCSBNEBEQ"
flags:  .asc "CLCSECCLISEITYACLVCLDSED"
others: .asc "BRKJSRRTIRTSSTYLDYCPYCPX"
odd:    .asc "TXSTSXBITJMP"
nobody: .asc "???"
        .if iie
newer:  .asc "TSBTRBSTZBRAPHYPLYPHXPLX"
        .endif
