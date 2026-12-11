#!/usr/bin/env perl
# Copyright SUSE LLC
# SPDX-License-Identifier: GPL-2.0-or-later

use Test::Most;
use Test::Warnings;
use FindBin '$Bin';
use File::Spec;
use File::Temp qw(tempdir);

my $root = File::Spec->rel2abs("$Bin/..");
my $long_subject = 'ci(mergify): rename `status-success`, `status-failure` and `status-neutral` to'
  . ' `check-success`, `check-failure` and `check-neutral`';

SKIP: {
    skip 'gitlint not installed', 8 if system 'which gitlint >/dev/null 2>&1';

    my $dir = tempdir(CLEANUP => 1);
    chdir $dir or die "Cannot enter $dir: $!";
    my @git = qw(git -c user.email=test@example.com -c user.name=Test -c commit.gpgsign=false);
    ok system(@git, 'init', '-b', 'main') == 0, 'scratch repository created' or BAIL_OUT 'Cannot create scratch repository';
    ok system(@git, 'commit', '--allow-empty', '-m', 'feat: add something') == 0, 'base commit created';
    ok system(@git, 'commit', '--allow-empty', '-m', "ci(other): $long_subject") == 0, 'long non-mergify subject committed';
    ok system(@git, 'commit', '--allow-empty', '-m', $long_subject) == 0, 'generated mergify subject committed';

    my $lint = "gitlint --config '$root/.gitlint'";
    my $non_mergify_output = qx{$lint --commits HEAD~2..HEAD~1 2>&1};
    isnt $? >> 8, 0, 'long non-mergify subject rejected';
    like $non_mergify_output, qr/T1 Title exceeds max length/, 'T1 reported for long non-mergify subject';

    my $mergify_output = qx{$lint --commits HEAD~1..HEAD 2>&1};
    is $? >> 8, 0, 'generated mergify subject accepted';
    is $mergify_output, '', 'nothing reported for generated mergify subject';
}

done_testing;
