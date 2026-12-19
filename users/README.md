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

## Personal data

This repository is public. Real names of staff or students never go into it.

- **Staff** (real people): `secrets/staff.yaml`, sops-encrypted, key `staff_csv`.
  On mkuu1 it is at `/run/secrets/staff_csv`, which `provision-staff.sh` reads by
  default. Edit with `sops secrets/staff.yaml`.
- **Students:** `students.example.csv` is **made up**, test data for the lab;
  so are the photos `student10013.jpg` and `student10014.jpg` in the KaziLab
  repository (AI-generated). Real student data is passed to
  `provision-students.sh` as a path outside the repository.
- `.gitignore` keeps any other `users/*.csv` out of the repository.
- The lldap admin password comes from sops (`/run/secrets/lldap_bind_password`
  on mkuu1), not from the scripts.

## Files

- `provision-staff.sh`: admins and teachers from `uid,username,fullname,role`
  (no comment lines: every line except the header becomes an account).
- `students.example.csv`: fictional student roster, `provision-students.sh`.
- `ramge/`: admin SSH keys.
