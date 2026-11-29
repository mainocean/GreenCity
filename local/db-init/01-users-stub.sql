-- Local-only stub. In the shared GreenCity/GreenCityUser database the `users`
-- table is created by GreenCityUser. GreenCity's Liquibase changeset
-- update-greencity_user-add_email_field copies emails from it into
-- greencity_users by name, then sets email NOT NULL. The rows below match the
-- service accounts seeded by earlier GreenCity changesets.
CREATE TABLE IF NOT EXISTS users (
    name  VARCHAR(255),
    email VARCHAR(255)
);

INSERT INTO users (name, email) VALUES
    ('UBS',          'ubs@greencity.local'),
    ('GREENCITY',    'greencity@greencity.local'),
    ('AI Generated', 'ai@greencity.local');
