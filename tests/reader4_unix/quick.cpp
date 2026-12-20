#include <QtQuickTest/quicktest.h>
#include <cstring>

int checkNarration(int argc, char **argv);

int main(int argc, char **argv)
{
    if (argc > 1 && std::strcmp(argv[1], "--narration") == 0)
        return checkNarration(argc - 1, argv + 1);
    return quick_test_main(argc, argv, "reader4", nullptr);
}
