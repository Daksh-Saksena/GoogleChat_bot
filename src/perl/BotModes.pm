package BotModes;

use strict;
use warnings;
use Exporter 'import';

our @EXPORT_OK = qw(
    is_daksh_reply_user
    is_sam_altman_mode_command
    is_sam_altman_deactivation_command
    mentions_ram
);

sub is_daksh_reply_user {
    my ($sender) = @_;
    return 0 unless ref($sender) eq 'HASH';
    my $email = lc($sender->{email} // '');
    $email =~ s/^\s+|\s+$//g;
    return $email eq 'dakshsaksena2011@gmail.com' ? 1 : 0;
}

sub is_sam_altman_mode_command {
    my ($text) = @_;
    return defined($text) && !ref($text) && $text =~ /\bsonny\s+ram\b/i ? 1 : 0;
}

sub is_sam_altman_deactivation_command {
    my ($text) = @_;
    return defined($text) && !ref($text) && $text =~ /\bsonny\s+no\s+ram\b/i ? 1 : 0;
}

sub mentions_ram {
    my ($text) = @_;
    return defined($text) && !ref($text) && $text =~ /\bram\b/i ? 1 : 0;
}

1;
