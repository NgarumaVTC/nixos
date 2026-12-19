# Users

## Naming scheme (decided 19 December 2026)

The login name is also the mail name: login `ramge` ↔ `ramge@ngarumavtc.org`. One
name everywhere: school server (lldap), website, mail.

1. **Normal case:** the surname, lower case, ASCII only: `ramge`, `msoya`, `mrosso`.
   Each person says which of their names is the surname; it is not guessed from
   the order in which the names are written.
2. **Collision known when the accounts are created** (for example a married
   couple): everyone concerned gets initial.surname: `m.mau`, `s.mau`. Nobody gets
   the plain surname, so that nobody is preferred or mixed up. A shared address
   such as `mau@` can forward to both once mail runs.
3. **Collision that arises later:** the existing account keeps its name; only the
   newcomer gets initial.surname. Renaming is expensive (home directory, mail,
   habit).
4. **Same initial as well** (Michael and Matthias Mau): first name in full,
   `michael.mau`. No double initials.

Students keep `student<10000 + id>` (`student10013`), see `provision-students.sh`.

## Files

- `staff.csv`: admins and teachers, `uid,username,fullname,role`; no comment
  lines, `provision-staff.sh` reads every line except the header.
- `students.csv`: student roster, `provision-students.sh`.
- `ramge/`: admin SSH keys.
