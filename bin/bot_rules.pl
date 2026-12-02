use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../src/perl";
use JSON::PP qw(decode_json encode_json);
use BotModes qw(
    is_daksh_reply_user
    is_sam_altman_mode_command
    is_sam_altman_deactivation_command
    mentions_ram
);

while (my $line = <STDIN>) {
    my $request = decode_json($line);
    my @results;

    for my $check (@{$request->{checks} // []}) {
        my $name = $check->{name} // '';
        my $result;

        if ($name eq 'isDakshReplyUser') {
            $result = is_daksh_reply_user($check->{sender});
        } elsif ($name eq 'isSamAltmanModeCommand') {
            $result = is_sam_altman_mode_command($check->{text});
        } elsif ($name eq 'isSamAltmanDeactivationCommand') {
            $result = is_sam_altman_deactivation_command($check->{text});
        } elsif ($name eq 'mentionsRam') {
            $result = mentions_ram($check->{text});
        } else {
            die "Unsupported bot rule: $name";
        }

        push @results, { name => $name, result => $result ? JSON::PP::true : JSON::PP::false };
    }

    print encode_json({ results => \@results }), "\n";
}
