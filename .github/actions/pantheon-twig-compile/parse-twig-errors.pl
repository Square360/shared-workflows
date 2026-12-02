#!/usr/bin/env perl
# Reads `drush twig:compile` output (stdin) and prints one line per problem:
#   T<TAB>path<TAB>message in "path" at line N   a template that did not compile
#   O<TAB>-<TAB>message                          an [error] with no template in it
#
# Drush 13 logs "[error]  <message>" and carries on. Drush 12 and older throw:
# Symfony prints "In Parser.php line 101:" and the message wrapped at the
# console width, so a path can break across lines. Each log block is joined
# before matching; whitespace inside a template path is dropped (Drupal
# template paths never contain spaces).
use strict;
use warnings;

local $/;
my $log = <STDIN> // '';
# Terminus's own log lines (timestamped) are about Terminus, never a template.
$log =~ s/^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d \S+ \[\w+\].*\n?//mg;
my %seen;
for my $block (split /(?=\[(?:error|success|warning|notice|info|debug)\]|^\s*In \S+ line \d+:)/m, $log) {
  my $is_error = $block =~ s/^\s*\[error\]//;
  my $is_exception = !$is_error && $block =~ s/^\s*In \S+ line \d+://;
  next unless $is_error || $is_exception;
  if ($block =~ /^\s*(.*?)\s+in\s+"([^"]+?)"\s+at\s+line\s+(\d+)/s) {
    my ($msg, $path, $line) = ($1, $2, $3);
    $msg =~ s/\s+/ /g;
    $path =~ s/\s+//g;
    next unless $path =~ /\.twig$/;
    my $rec = "$msg in \"$path\" at line $line";
    print "T\t$path\t$rec\n" unless $seen{$rec}++;
  }
  elsif ($is_error) {
    (my $msg = $block) =~ s/\s+/ /g;
    $msg =~ s/^ | $//g;
    print "O\t-\t$msg\n" if $msg ne '' && !$seen{$msg}++;
  }
}
