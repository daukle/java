return {
temurin={templates={
"linux/x86_64 https://example.com/{v}+{b}-linux.tar.gz jdk-{v}+{b}",
"windows/x86_64 https://example.com/{v}+{b}-windows.zip jdk-{v}+{b}",
},releases={
"21.0.5+11|1! aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
"21.0.3+9|1! 2222222222222222222222222222222222222222222222222222222222222222",
"21.0.3+9.1|1 3333333333333333333333333333333333333333333333333333333333333333",
"21.0.4+7|1 bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
"21.0.4+9.1|1 cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc|2 dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
"21.0.4+10|1! eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
"17.0.1+12|1! ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
}},
zulu={templates={
"linux/x86_64 https://example.com/zulu{b}-{v}.tar.gz zulu{b}-{v}",
"linux/aarch64 https://example.com/zulu{b}-{v}-arm.tar.gz zulu{b}-{v}",
},releases={
"17.0.1+17.30.15|1 0000000000000000000000000000000000000000000000000000000000000000",
"9.0.7+9.0.7.1|2 1111111111111111111111111111111111111111111111111111111111111111",
}},
}
