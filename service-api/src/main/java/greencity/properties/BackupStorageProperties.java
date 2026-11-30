package greencity.properties;

import greencity.constant.ErrorMessage;
import jakarta.annotation.PostConstruct;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;

/**
 * Settings for database backups in Google Cloud Storage. Values are read from
 * the environment on every call, like the other *Properties classes. The bucket
 * is validated only when backups are enabled, so the application starts without
 * any cloud configuration.
 */
@Component
@RequiredArgsConstructor
@Slf4j
public class BackupStorageProperties {
    static final String ENABLED = "greencity.backup.enabled";
    static final String BUCKET = "greencity.backup.gcs.bucket";
    static final String PREFIX = "greencity.backup.gcs.prefix";
    static final String SIGNED_URL_MINUTES = "greencity.backup.signed-url-minutes";
    static final long DEFAULT_SIGNED_URL_MINUTES = 15;

    private final Environment environment;

    /**
     * Fails fast at startup when backups are enabled without a bucket.
     */
    @PostConstruct
    public void validateProperties() {
        if (isEnabled()) {
            getBucket();
            log.info("Backup storage properties validated successfully.");
        } else {
            log.info("Database backups to GCS are disabled.");
        }
    }

    public boolean isEnabled() {
        return environment.getProperty(ENABLED, Boolean.class, false);
    }

    /**
     * Returns the GCS bucket for backups.
     *
     * @return bucket name
     * @throws IllegalStateException when the bucket is not configured
     */
    public String getBucket() {
        String bucket = environment.getProperty(BUCKET);
        if (!StringUtils.hasText(bucket)) {
            log.error(ErrorMessage.BACKUP_BUCKET_NOT_SET);
            throw new IllegalStateException(ErrorMessage.BACKUP_BUCKET_NOT_SET);
        }
        return bucket;
    }

    public String getPrefix() {
        return environment.getProperty(PREFIX, "");
    }

    public long getSignedUrlMinutes() {
        return environment.getProperty(SIGNED_URL_MINUTES, Long.class, DEFAULT_SIGNED_URL_MINUTES);
    }
}
