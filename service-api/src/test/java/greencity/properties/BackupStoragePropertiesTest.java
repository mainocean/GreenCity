package greencity.properties;

import greencity.constant.ErrorMessage;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.core.env.Environment;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class BackupStoragePropertiesTest {
    @Mock
    private Environment environment;

    @InjectMocks
    private BackupStorageProperties properties;

    @Test
    void disabledByDefaultAndStartsWithoutBucket() {
        when(environment.getProperty(BackupStorageProperties.ENABLED, Boolean.class, false)).thenReturn(false);

        assertFalse(properties.isEnabled());
        assertDoesNotThrow(() -> properties.validateProperties());
    }

    @Test
    void enabledWithoutBucketFailsFast() {
        when(environment.getProperty(BackupStorageProperties.ENABLED, Boolean.class, false)).thenReturn(true);
        when(environment.getProperty(BackupStorageProperties.BUCKET)).thenReturn(" ");

        IllegalStateException ex = assertThrows(IllegalStateException.class, () -> properties.validateProperties());
        assertEquals(ErrorMessage.BACKUP_BUCKET_NOT_SET, ex.getMessage());
    }

    @Test
    void enabledWithBucket() {
        when(environment.getProperty(BackupStorageProperties.ENABLED, Boolean.class, false)).thenReturn(true);
        when(environment.getProperty(BackupStorageProperties.BUCKET)).thenReturn("gc-dev-db-backups");

        assertTrue(properties.isEnabled());
        assertDoesNotThrow(() -> properties.validateProperties());
        assertEquals("gc-dev-db-backups", properties.getBucket());
    }

    @Test
    void prefixAndSignedUrlMinutes() {
        when(environment.getProperty(BackupStorageProperties.PREFIX, "")).thenReturn("db-backups/");
        when(environment.getProperty(BackupStorageProperties.SIGNED_URL_MINUTES, Long.class,
            BackupStorageProperties.DEFAULT_SIGNED_URL_MINUTES)).thenReturn(15L);

        assertEquals("db-backups/", properties.getPrefix());
        assertEquals(15L, properties.getSignedUrlMinutes());
    }
}
