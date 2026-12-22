// Samodzielny typ EventRegistrationToken dla MinGW na systemie plikow
// bez rozroznia wielkosci liter (np. NTFS): nie wolno tu includowac
// <eventtoken.h>, bo trafiloby na ten sam plik. Straznik __eventtoken_h__
// jest zgodny z naglowkiem mingw-w64, wiec pozniejsze wlaczenie systemowego
// eventtoken.h jest bezpiecznym no-op. Typ zgodny z EventToken.h SDK.
#ifndef __eventtoken_h__
#define __eventtoken_h__

struct EventRegistrationToken {
    long long value;
};
typedef struct EventRegistrationToken EventRegistrationToken;

#endif
