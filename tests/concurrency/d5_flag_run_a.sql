-- Demo 5, session A: a red-flag run that is still going (holds the run lock for 2 s), C-16.
SELECT GET_LOCK('ev_detect_flags', 0) AS a_got_lock;
DO SLEEP(2);
DO RELEASE_LOCK('ev_detect_flags');
