#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Port davidjo/snd_hda_macbookpro cirrus_apple.h to kernels where
codec->jacktbl is a linked list (struct hda_jack_tbl *jacktbl, *jacktbl_last;
int jacktbl_used) instead of a struct snd_array (seen in 7.3).

The new code is wrapped in #ifdef CS8409_JACKTBL_LIST; the build script defines
it only when the target kernel's hda_codec.h has jacktbl_last.
Usage: snd-jacktbl-list.py path/to/cirrus_apple.h
"""
import sys

p = sys.argv[1]
s = open(p).read()


def rep(old, new):
    global s
    assert s.count(old) == 1, old[:70]
    s = s.replace(old, new)


# 1. any_jack_tbl_get_from_nid
rep('''        struct hda_jack_tbl *jack = codec->jacktbl.list;
        int i;

        if (!nid || !jack)
                return NULL;
        for (i = 0; i < codec->jacktbl.used; i++, jack++)
                if (jack->nid == nid)
                        return jack;
        return NULL;
}''', '''#ifdef CS8409_JACKTBL_LIST
        struct hda_jack_tbl *jack;

        if (!nid)
                return NULL;
        for (jack = codec->jacktbl; jack; jack = jack->next)
                if (jack->nid == nid)
                        return jack;
        return NULL;
#else
        struct hda_jack_tbl *jack = codec->jacktbl.list;
        int i;

        if (!nid || !jack)
                return NULL;
        for (i = 0; i < codec->jacktbl.used; i++, jack++)
                if (jack->nid == nid)
                        return jack;
        return NULL;
#endif
}''')

# 2. jack table entry allocation
rep('''        jack = snd_array_new(&codec->jacktbl);
        if (!jack)
                return NULL;
        jack->nid = nid;''', '''#ifdef CS8409_JACKTBL_LIST
        jack = kzalloc(sizeof(*jack), GFP_KERNEL);
        if (!jack)
                return NULL;
        if (!codec->jacktbl)
                codec->jacktbl = jack;
        else
                codec->jacktbl_last->next = jack;
        codec->jacktbl_last = jack;
        codec->jacktbl_used++;
#else
        jack = snd_array_new(&codec->jacktbl);
        if (!jack)
                return NULL;
#endif
        jack->nid = nid;''')

rep('''                jack->tag = codec->jacktbl.used;''', '''#ifdef CS8409_JACKTBL_LIST
                jack->tag = codec->jacktbl_used;
#else
                jack->tag = codec->jacktbl.used;
#endif''')

# 3. debug dump
rep('''        struct hda_jack_tbl *jack = codec->jacktbl.list;
        int i;
        struct hda_jack_callback *cb;

        for (i = 0; i < codec->jacktbl.used; i++, jack++) {''', '''        struct hda_jack_tbl *jack;
        int i;
        struct hda_jack_callback *cb;

#ifdef CS8409_JACKTBL_LIST
        for (i = 0, jack = codec->jacktbl; jack; i++, jack = jack->next) {
#else
        for (i = 0, jack = codec->jacktbl.list; i < codec->jacktbl.used; i++, jack++) {
#endif''')

open(p, "w").write(s)
print("cirrus_apple.h: jacktbl linked-list port applied")
