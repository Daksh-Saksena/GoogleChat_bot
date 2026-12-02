use strict;
use warnings;
use Test::More;
use FindBin;

use lib "$FindBin::Bin/../../src/perl";
use BotModes qw(
    is_daksh_reply_user
    is_sam_altman_mode_command
    is_sam_altman_deactivation_command
    mentions_ram
);

ok(is_daksh_reply_user({ email => 'DakshSaksena2011@gmail.com' }));
ok(!is_daksh_reply_user({ email => 'someone@example.com' }));
ok(!is_daksh_reply_user({ name => 'users/123' }));
ok(is_sam_altman_mode_command('@sonny ram please'));
ok(!is_sam_altman_mode_command('Sonny no ram'));
ok(is_sam_altman_deactivation_command('Sonny no ram'));
ok(!is_sam_altman_deactivation_command('Sonny ram'));
ok(mentions_ram('What did Ram say?'));
ok(!mentions_ram('programming is fun'));
done_testing();
